"""Safety boundaries for release automation; no network, signing or Xcode required."""
import io
import json
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'scripts'))
from release_tools import core as release


class SnapshotTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.base = Path(self.tmp.name)
        self.root = self.base / 'repo'
        self.root.mkdir()
        self.git('init', '-q', '-b', 'main')
        self.git('config', 'user.name', 'Release Tests')
        self.git('config', 'user.email', 'release@example.invalid')
        self.git('config', 'commit.gpgsign', 'false')
        self.write('README.md', 'Public\n')
        self.git('add', 'README.md')
        self.git('commit', '-qm', 'Initial')
        self.work = self.base / 'snapshot'
        self.work.mkdir()

    def git(self, *args):
        return subprocess.check_output(['git', *args], cwd=self.root, stderr=subprocess.PIPE)

    def write(self, name, data):
        p = self.root / name
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(data)
        return p

    def test_allowlist_python_and_index_unchanged(self):
        self.write('scripts/tool.py', 'print("public")\n')
        self.write('tests/test_tool.py', '# public\n')
        self.write('data-model/private.py', '# never publish\n')
        self.write('unknown/secret', 'private\n')
        before = (self.root / '.git/index').read_bytes()
        source, _, tree = release.snapshot(self.root, self.work)
        self.assertTrue((source / 'scripts/tool.py').exists())
        self.assertFalse((source / 'data-model').exists())
        self.assertFalse((source / 'unknown').exists())
        self.assertEqual(before, (self.root / '.git/index').read_bytes())
        self.assertEqual(len(tree), 40)

    def test_issue_templates_snapshot_preserves_files_and_index(self):
        files = {
            '.github/ISSUE_TEMPLATE/bug_report.yml': 'name: Bug report\n',
            '.github/ISSUE_TEMPLATE/config.yml': 'blank_issues_enabled: true\n',
        }
        for name, data in files.items():
            self.write(name, data)
        self.git('add', '.github/ISSUE_TEMPLATE')
        before = (self.root / '.git/index').read_bytes()
        source, _, _ = release.snapshot(self.root, self.work)
        for name, data in files.items():
            self.assertEqual((source / name).read_text(), data)
        self.assertEqual(before, (self.root / '.git/index').read_bytes())
        self.assertFalse(release.public_path('.github/ISSUE_TEMPLATE/private.yml'))
        self.assertFalse(release.public_path('.github/ISSUE_TEMPLATE/.env'))

    def test_community_files_snapshot_preserves_files_and_index(self):
        files = {
            'CONTRIBUTING.md': '# Contributing\n',
            'SECURITY.md': '# Security policy\n',
            '.github/PULL_REQUEST_TEMPLATE.md': '## What changed\n',
            '.github/ISSUE_TEMPLATE/feature_request.yml': 'name: Filter or service request\n',
            'docs/how-it-works.svg': '<svg xmlns="http://www.w3.org/2000/svg"/>\n',
        }
        for name, data in files.items():
            self.write(name, data)
        png = b'\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR'
        (self.root / 'docs/screens.png').write_bytes(png)
        self.git('add', *files, 'docs/screens.png')
        before = (self.root / '.git/index').read_bytes()
        source, _, _ = release.snapshot(self.root, self.work)
        for name, data in files.items():
            self.assertEqual((source / name).read_text(), data)
        self.assertEqual((source / 'docs/screens.png').read_bytes(), png)
        self.assertEqual(before, (self.root / '.git/index').read_bytes())
        self.assertFalse(release.public_path('docs/private-notes.md'))
        self.assertFalse(release.public_path('.github/FUNDING.yml'))

    def test_website_snapshot_preserves_public_assets_and_index(self):
        files = {
            '.github/workflows/website.yml': 'name: Website\n',
            'website/.nojekyll': '',
            'website/CNAME': 'slowth.app\n',
            'website/index.html': '<h1>Slowth</h1>\n',
            'website/ru/support.html': '<h1>Support</h1>\n',
            'website/localization/messages/ru.json': '{"title": "Slowth"}\n',
            'website/img/logo.svg': '<svg xmlns="http://www.w3.org/2000/svg"/>\n',
        }
        for name, data in files.items():
            self.write(name, data)
        self.git('add', '.github/workflows/website.yml')
        before = (self.root / '.git/index').read_bytes()
        source, _, _ = release.snapshot(self.root, self.work)
        for name, data in files.items():
            self.assertEqual((source / name).read_text(), data)
        self.assertEqual(before, (self.root / '.git/index').read_bytes())

    def test_website_cannot_publish_private_files(self):
        for name in ('website/.env.production', 'website/dataset/private.csv',
                     'website/signing.key', 'website/model.mlpackage/Manifest.json',
                     '.github/workflows/unreviewed.yml'):
            with self.subTest(name=name):
                file = self.write(name, '{}\n')
                self.git('add', name)
                with self.assertRaisesRegex(RuntimeError, 'Non-public staged'):
                    release.snapshot(self.root, self.work)
                self.git('reset', '-q', 'HEAD', '--', name)
                file.unlink()

    def test_website_content_is_still_scanned(self):
        self.write('website/index.html', '-----BEGIN ' + 'PRIVATE KEY-----\n')
        with self.assertRaisesRegex(RuntimeError, 'Private key in website/index.html'):
            release.snapshot(self.root, self.work)

    def test_private_staged_file_stops_without_changing_index(self):
        self.write('data-model/private.py', '# private\n')
        self.git('add', 'data-model/private.py')
        before = (self.root / '.git/index').read_bytes()
        with self.assertRaisesRegex(RuntimeError, 'Non-public staged'):
            release.snapshot(self.root, self.work)
        self.assertEqual(before, (self.root / '.git/index').read_bytes())

    def test_nested_private_path_is_rejected(self):
        self.write('scripts/dataset/private.csv', 'private\n')
        with self.assertRaisesRegex(RuntimeError, 'Non-public file'):
            release.snapshot(self.root, self.work)

    def test_symlink_is_rejected(self):
        (self.root / 'App').mkdir()
        (self.root / 'App/key').symlink_to('/etc/passwd')
        with self.assertRaisesRegex(RuntimeError, 'Symlink'):
            release.snapshot(self.root, self.work)

    def test_unknown_tracked_path_is_rejected(self):
        self.write('private.txt', 'private\n')
        self.git('add', 'private.txt')
        self.git('commit', '-qm', 'Private local ancestor')
        with self.assertRaisesRegex(RuntimeError, 'Non-public file'):
            release.snapshot(self.root, self.work)

    def test_deleted_retired_tools_are_removed(self):
        old = self.write('pyproject.toml', '[project]\n')
        self.git('add', 'pyproject.toml')
        self.git('commit', '-qm', 'Old tool')
        old.unlink()
        source, _, _ = release.snapshot(self.root, self.work)
        self.assertFalse((source / 'pyproject.toml').exists())

    def test_export_ignore_cannot_hide_file(self):
        (self.root / '.git/info/attributes').write_text('README.md export-ignore\n')
        with self.assertRaisesRegex(RuntimeError, 'omitted files'):
            release.snapshot(self.root, self.work)

    def test_root_gitattributes_may_hold_linguist_statistics(self):
        body = '# GitHub language statistics only\nwebsite/** linguist-documentation\n'
        self.write('.gitattributes', body)
        self.write('website/index.html', '<h1>Slowth</h1>\n')
        self.git('add', '.gitattributes', 'website/index.html')
        self.git('commit', '-qm', 'Language statistics')
        source, _, _ = release.snapshot(self.root, self.work)
        self.assertEqual((source / '.gitattributes').read_text(), body)
        self.assertEqual((source / 'website/index.html').read_text(), '<h1>Slowth</h1>\n')
        self.assertTrue(release.public_path('.gitattributes'))
        for name in ('website/.gitattributes', 'App/.gitattributes',
                     'scripts/release_tools/.gitattributes', '.gitmodules', 'App/.gitmodules'):
            with self.subTest(name=name):
                self.assertFalse(release.public_path(name))

    def test_gitattributes_cannot_change_git_behaviour(self):
        for body in ('README.md export-ignore\n', 'README.md export-subst\n',
                     '* text=auto eol=crlf\n', '*.png filter=lfs diff=lfs merge=lfs -text\n',
                     'website/** linguist-documentation -diff\n',
                     '[attr]stats linguist-documentation\n', '* linguist-language=Swift\n',
                     'website/** linguist-generated\n', 'website/**\n',
                     '"web site/**" linguist-documentation\n'):
            with self.subTest(body=body):
                with self.assertRaisesRegex(RuntimeError, 'Only GitHub Linguist statistics'):
                    release.check_contents('.gitattributes', body.encode())
        with self.assertRaisesRegex(RuntimeError, 'UTF-8'):
            release.check_contents('.gitattributes', b'website/** linguist-documentation \xff\n')
        for body in ('', '\n# comment only\n', 'website/** linguist-documentation\n',
                     'vendor/** linguist-vendored=true\nDebug/** -linguist-detectable\n'):
            with self.subTest(allowed=body):
                release.check_contents('.gitattributes', body.encode())

    def test_committed_gitattributes_is_checked_in_snapshot(self):
        self.write('.gitattributes', 'README.md export-ignore\n')
        self.git('add', '.gitattributes')
        self.git('commit', '-qm', 'Hide a file from archives')
        with self.assertRaisesRegex(RuntimeError, 'Only GitHub Linguist statistics'):
            release.snapshot(self.root, self.work)

    def test_repository_gitattributes_is_statistics_only(self):
        path = release.ROOT / '.gitattributes'
        release.check_contents('.gitattributes', path.read_bytes())
        self.assertIn('website/** linguist-documentation', path.read_text().splitlines())


class BundleTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        (self.root / 'RealtimeShield').mkdir()
        for runtime in release.RUNTIME_HASHES:
            (self.root / runtime).write_text('{}')

    def archive(self, names, kind=tarfile.REGTYPE):
        path = self.root / 'models.tar.gz'
        with tarfile.open(path, 'w:gz') as tar:
            for name in names:
                entry = tarfile.TarInfo(name)
                entry.type = kind
                entry.linkname = '/etc/passwd' if kind == tarfile.SYMTYPE else ''
                entry.size = 2 if kind == tarfile.REGTYPE else 0
                tar.addfile(entry, io.BytesIO(b'{}') if entry.size else None)
        return path

    def test_traversal_links_duplicates_and_extras(self):
        for names, kind in [(['../escape'], tarfile.REGTYPE),
                            (['/tmp/escape'], tarfile.REGTYPE),
                            ([release.RUNTIME], tarfile.SYMTYPE),
                            ([release.RUNTIME, release.RUNTIME], tarfile.REGTYPE),
                            (['data-model/private.py'], tarfile.REGTYPE)]:
            with self.subTest(names=names, kind=kind):
                with self.assertRaisesRegex(RuntimeError, 'Unsafe'):
                    release.install_models(self.root, self.root, self.archive(names, kind))

    def test_incomplete_bundle(self):
        with self.assertRaisesRegex(RuntimeError, 'Incomplete'):
            release.install_models(self.root, self.root, self.archive([release.RUNTIME]))

    def test_runtime_mismatch(self):
        (self.root / release.RUNTIME).write_text('changed')
        with self.assertRaisesRegex(RuntimeError, 'metadata differs'):
            release.install_models(self.root, self.root, self.archive([release.RUNTIME]))

    def test_complete_but_corrupt_bundle(self):
        with self.assertRaisesRegex(RuntimeError, 'SHA-256 mismatch'):
            release.install_models(self.root, self.root, self.archive(sorted(release.model_files())))

    def test_prepared_assets_preserve_legacy_bundle_paths(self):
        app = self.root / 'app'
        app.mkdir()
        for name in release.model_files() - set(release.RUNTIME_HASHES):
            path = app / release.artifact_path(name)
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b'model')
        with patch.object(release, 'verify_models') as verify:
            release.install_models(self.root, app, None)
            verify.assert_called_once_with(self.root)
        for name in release.model_files() - set(release.RUNTIME_HASHES):
            self.assertEqual((self.root / release.artifact_path(name)).read_bytes(), b'model')
            self.assertTrue(name.startswith('data-model/exports/'))
        self.assertFalse((self.root / 'data-model').exists())

    def test_dataset_link_is_not_a_model_source(self):
        app = self.root / 'app'
        app.mkdir()
        (app / 'data-model').symlink_to('../slowth-dataset')
        with self.assertRaisesRegex(RuntimeError, 'Invalid model input'):
            release.install_models(self.root, app, None)

    def test_nested_model_escape_is_rejected(self):
        app = self.root / 'app'
        (app / 'Models').mkdir(parents=True)
        outside = self.root / 'outside'
        outside.mkdir()
        (app / 'Models/exports').symlink_to(outside)
        for name in release.model_files() - set(release.RUNTIME_HASHES):
            path = app / release.artifact_path(name)
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b'model')
        with self.assertRaisesRegex(RuntimeError, 'Invalid model input'):
            release.install_models(self.root, app, None)

    def test_real_model_roundtrip(self):
        if not (release.ROOT / release.MODEL_DIR).exists():
            self.skipTest('Private local model inputs are unavailable')
        for runtime in release.RUNTIME_HASHES:
            (self.root / runtime).write_bytes((release.ROOT / runtime).read_bytes())
        (self.root / 'RealtimeShield/FlatClassifier.swift').write_bytes((release.ROOT / 'RealtimeShield/FlatClassifier.swift').read_bytes())
        release.install_models(self.root, release.ROOT, None)
        bundle = self.root / 'roundtrip.tar.gz'
        release.model_bundle(self.root, bundle)
        second = self.root / 'different-name.tar.gz'
        release.model_bundle(self.root, second)
        self.assertEqual(bundle.read_bytes(), second.read_bytes())
        release.install_models(self.root, release.ROOT, bundle)
        weight = next((self.root / release.MODEL_DIR).rglob('weight.bin'))
        weight.write_bytes(b'corrupted')
        with self.assertRaisesRegex(RuntimeError, 'Model SHA-256 mismatch'):
            release.verify_models(self.root)


class PreflightTests(unittest.TestCase):
    def test_reject_private_material_and_bad_json(self):
        for data in [b'-----BEGIN ' + b'PRIVATE KEY-----', b'-----BEGIN PGP ' + b'PRIVATE KEY BLOCK-----',
                     b'/Users/' + b'alice/private/checkpoint.pt']:
            with self.assertRaises(RuntimeError):
                release.check_contents('file.txt', data)
        with self.assertRaises(ValueError):
            release.check_contents('metadata.json', b'{broken')

    def test_unpublished_history_or_existing_tag_blocks(self):
        for remote in [b'other\trefs/heads/main\n', b'head\trefs/heads/main\nsha\trefs/tags/v1.0.0\n']:
            with patch.object(release, 'git', side_effect=[b'main\n', remote]):
                with self.assertRaisesRegex(RuntimeError, 'origin/main'):
                    release.remote_preflight(release.ROOT, 'head', 'v1.0.0')

    def test_no_automatic_signing_key(self):
        with patch.object(release, 'run') as run:
            with self.assertRaisesRegex(RuntimeError, 'Explicit GPG'):
                release.signing_key(None)
            run.assert_not_called()

    def test_signature_must_match_requested_primary_key(self):
        result = subprocess.CompletedProcess([], 0, b'', b'[GNUPG:] VALIDSIG SUBKEY 2026-01-01 0 0 4 0 22 8 00 PRIMARY\n')
        with patch.object(release.subprocess, 'run', return_value=result):
            release.verify_signature(release.ROOT, 'commit', 'sha', 'PRIMARY')
            with self.assertRaisesRegex(RuntimeError, 'requested GPG key'):
                release.verify_signature(release.ROOT, 'tag', 'tag', 'WRONG')

    def test_version_target_override_and_ui_mismatch(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'WebExt').mkdir()
            (root / 'WebExt/manifest.json').write_text('{"version":"1.2.3"}')
            (root / 'WebExt/app.html').write_text('Slowth v1.2.3')
            spec = {'settings': {'base': {'MARKETING_VERSION': '1.2.3', 'CURRENT_PROJECT_VERSION': 12}},
                    'targets': {'Ext': {'settings': {'base': {'CURRENT_PROJECT_VERSION': 11}}}}}
            with patch.object(release, 'run', return_value=json.dumps(spec).encode()):
                with self.assertRaisesRegex(RuntimeError, 'Inconsistent'):
                    release.versions(root)
            del spec['targets']
            (root / 'WebExt/app.html').write_text('Slowth v1.2.2')
            with patch.object(release, 'run', return_value=json.dumps(spec).encode()):
                with self.assertRaisesRegex(RuntimeError, 'UI version'):
                    release.versions(root)


if __name__ == '__main__':
    unittest.main()
