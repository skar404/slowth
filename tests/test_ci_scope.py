import importlib.util
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('ci_scope', ROOT / 'scripts/ci_scope.py')
ci_scope = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ci_scope)


def diff(*entries):
    return b''.join(status.encode() + b'\0' + name.encode() + b'\0' for status, name in entries)


ALL_SOURCE = {'website': False, 'apps': True, 'chrome': True, 'firefox': True, 'android': True}


def jobs(result):
    return {job for job in ci_scope.JOBS if result[job]}


class ScopeTests(unittest.TestCase):
    def test_website_changes_skip_app_and_browser_jobs_on_pr_and_push(self):
        changes = diff(('M', 'website/ru/index.html'), ('A', 'website/new page.html'),
                       ('D', 'website/old.html'), ('M', 'scripts/render_slowth.py'),
                       ('M', '.github/workflows/website.yml'), ('M', '.github/workflows/ci.yml'),
                       ('M', 'scripts/ci_scope.py'), ('M', 'tests/test_ci_scope.py'))
        for event in ['pull_request', 'push']:
            self.assertEqual(jobs(ci_scope.classify(changes, event)), {'website'})

    def test_each_area_selects_only_the_jobs_it_can_affect(self):
        cases = {
            'Shared/Store.swift': {'apps'}, 'iOS/IOSWelcomeView.swift': {'apps'}, 'project.yml': {'apps'},
            'Localization/locales.json': {'apps'}, '.github/workflows/release-ci.yml': {'apps'},
            'scripts/release_tools/build.py': {'apps'},
            'scripts/future_slowth_app.py': {'apps'}, 'website-other/page.html': {'apps'},
            'WebExt/content/youtube.js': {'apps', 'chrome', 'firefox'},
            'WebExt/_locales/ru/messages.json': {'apps', 'chrome', 'firefox'},
            'BrowserExtensions/Chrome/target.json': {'chrome'},
            'BrowserExtensions/Firefox/permissions.js': {'firefox'},
            'BrowserExtensions/build.mjs': {'chrome', 'firefox'},
            'BrowserExtensions/Standalone/local-backend.js': {'chrome', 'firefox'},
            'BrowserExtensions/tests/build.test.cjs': {'chrome', 'firefox'},
            'BrowserExtensions/Edge/target.json': {'chrome', 'firefox'},
            '.github/workflows/browser-release.yml': {'chrome', 'firefox'},
            'android/app/src/main/assets/rules.json': {'android'},
            'android/gradle/libs.versions.toml': {'android'},
            '.github/workflows/android-release.yml': {'android'},
            'androidish/file.txt': {'apps'},
        }
        for path, expected in cases.items():
            with self.subTest(path=path):
                self.assertEqual(jobs(ci_scope.classify(diff(('M', path)), 'pull_request')), expected)
        mixed = diff(('M', 'website/index.html'), ('A', 'BrowserExtensions/Chrome/x.js'), ('D', 'iOS/a.swift'))
        self.assertEqual(jobs(ci_scope.classify(mixed, 'push')), {'website', 'chrome', 'apps'})

    def test_readme_edit_alone_selects_no_job(self):
        for event in ['pull_request', 'push']:
            result = ci_scope.classify(diff(('M', 'README.md')), event)
            self.assertTrue(result['readme_only'])
            self.assertEqual(jobs(result), set())

    def test_readme_exception_is_modification_only_and_alone(self):
        for event in ['pull_request', 'push']:
            for status in ['A', 'D']:
                result = ci_scope.classify(diff((status, 'README.md')), event)
                self.assertFalse(result['readme_only'])
                self.assertEqual(jobs(result), {'apps'})
            mixed = ci_scope.classify(diff(('M', 'README.md'), ('M', 'iOS/a.swift')), event)
            self.assertFalse(mixed['readme_only'])
            self.assertEqual(jobs(mixed), {'apps'})
            site = ci_scope.classify(diff(('M', 'README.md'), ('M', 'website/index.html')), event)
            self.assertEqual(jobs(site), {'website', 'apps'})

    def test_uncertain_input_requires_every_source_job(self):
        for raw in [b'', b'M\0website/index.html', b'R100\0website/a\0Shared/a\0', diff(('T', 'website/index.html'))]:
            result = ci_scope.classify(raw, 'pull_request')
            self.assertEqual({job: result[job] for job in ci_scope.JOBS}, ALL_SOURCE)
            self.assertFalse(result['readme_only'])
        self.assertEqual(jobs(ci_scope.classify(diff(('M', 'website/index.html')), 'workflow_dispatch')),
                         {'apps', 'chrome', 'firefox', 'android'})
        self.assertEqual(jobs(ci_scope.detect('push', '0' * 40, 'a' * 40)), {'apps', 'chrome', 'firefox', 'android'})

    def test_required_gate_rejects_failed_missing_or_unexpected_jobs(self):
        workflow = (ROOT / '.github/workflows/ci.yml').read_text()
        gate = workflow.rsplit('        run: |\n', 1)[1]
        gate = '\n'.join(line[10:] for line in gate.splitlines())
        pairs = {'website': ('WEBSITE_NEEDED', 'WEBSITE'), 'apps': ('APPS_NEEDED', 'SOURCE'),
                 'chrome': ('CHROME_NEEDED', 'CHROME'), 'firefox': ('FIREFOX_NEEDED', 'FIREFOX'),
                 'android': ('ANDROID_NEEDED', 'ANDROID')}

        def env(needed, **results):
            values = {'SCOPE': 'success', 'README_ONLY': 'false'}
            for job, (flag, result) in pairs.items():
                values[flag] = 'true' if job in needed else 'false'
                values[result] = 'success' if job in needed else 'skipped'
            values.update(results)
            return values

        cases = [
            (env({'website'}), True), (env({'apps'}), True), (env({'chrome'}), True),
            (env({'firefox'}), True), (env({'apps', 'chrome', 'firefox'}), True),
            (env({'website', 'apps', 'chrome', 'firefox'}), True),
            (env({'android'}), True), (env({'website', 'apps', 'chrome', 'firefox', 'android'}), True),
            (env({'android'}, ANDROID='failure'), False), (env({'android'}, ANDROID='skipped'), False),
            (env({'apps'}, ANDROID='success'), False), (env({'apps'}, ANDROID_NEEDED=''), False),
            (env({'chrome'}, SCOPE='failure'), False),
            (env({'chrome'}, CHROME='failure'), False), (env({'chrome'}, CHROME='skipped'), False),
            (env({'chrome'}, CHROME='cancelled'), False), (env({'chrome'}, FIREFOX='success'), False),
            (env({'chrome'}, SOURCE='success'), False), (env({'apps'}, SOURCE='failure'), False),
            (env({'firefox'}, FIREFOX='failure'), False), (env({'website'}, WEBSITE='failure'), False),
            (env({'website'}, WEBSITE='skipped'), False), (env({'apps'}, CHROME_NEEDED=''), False),
            (env(set()), False), (env(set(), README_ONLY=''), False),
            (env(set(), README_ONLY='true'), True),
            (env(set(), README_ONLY='true', SCOPE='failure'), False),
            (env(set(), README_ONLY='true', SOURCE='success'), False),
            (env(set(), README_ONLY='true', SOURCE='failure'), False),
            (env(set(), README_ONLY='true', WEBSITE='cancelled'), False),
        ]
        for values, passes in cases:
            with self.subTest(values=values):
                result = subprocess.run(['/bin/bash', '-e', '-c', gate], env=values, capture_output=True)
                self.assertEqual(result.returncode == 0, passes, result.stdout.decode())

    def test_real_git_rename_out_of_website_cannot_skip_app_checks(self):
        with tempfile.TemporaryDirectory() as tmp:
            def git(*args):
                return subprocess.check_output(['git', '-C', tmp, '-c', 'user.name=CI Test',
                    '-c', 'user.email=ci@example.invalid', '-c', 'commit.gpgsign=false', *args], stderr=subprocess.DEVNULL).decode().strip()
            git('init')
            page = Path(tmp) / 'website' / 'page.html'
            page.parent.mkdir(); page.write_text('page')
            git('add', '.'); git('commit', '-m', 'base'); base = git('rev-parse', 'HEAD')
            page.write_text('changed page')
            git('add', '.'); git('commit', '-m', 'site'); head = git('rev-parse', 'HEAD')
            original_run = subprocess.run
            def run_in_repo(*args, **kwargs):
                return original_run(*args, cwd=tmp, **kwargs)
            with patch.object(ci_scope.subprocess, 'run', side_effect=run_in_repo):
                self.assertEqual(jobs(ci_scope.detect('push', base, head)), {'website'})
                target = Path(tmp) / 'Shared'; target.mkdir()
                page.rename(target / 'page.swift')
                git('add', '-A'); git('commit', '-m', 'move to app'); head = git('rev-parse', 'HEAD')
                self.assertTrue(ci_scope.detect('pull_request', base, head)['apps'])


if __name__ == '__main__':
    unittest.main()
