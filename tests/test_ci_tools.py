"""The Xcode pinned for GitHub Actions and the iOS platform its archives need; no network."""
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / 'scripts/release_tools'


class PinnedXcodeTests(unittest.TestCase):
    def test_workflows_and_installer_name_the_same_xcode(self):
        installer = (TOOLS / 'install_tools.sh').read_text()
        version, build = re.search(r"\$'Xcode ([\d.]+)\\nBuild version (\w+)'", installer).groups()
        for name in ('ci.yml', 'release-ci.yml'):
            workflow = (ROOT / '.github/workflows' / name).read_text()
            self.assertEqual(re.findall(r'DEVELOPER_DIR: (.+)', workflow),
                             [f'/Applications/Xcode_{version}.app/Contents/Developer'], name)
        self.assertIn(f'Xcode {version} / {build}', (ROOT / 'docs/BUILD_TRUST.md').read_text())

    def test_every_ios_archive_follows_the_platform_step(self):
        workflow = (ROOT / '.github/workflows/release-ci.yml').read_text()
        self.assertEqual(workflow.count('install_ios_platform.sh'), 1)
        self.assertLess(workflow.index('install_ios_platform.sh'), workflow.index('scripts/release.py build'))


class IOSPlatformTests(unittest.TestCase):
    def run_script(self, runtimes, download=''):
        """Run the real script with fake Xcode tools; returns the process and the download commands."""
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / 'runtimes.json').write_text(json.dumps({'runtimes': runtimes}))
            fakes = {'xcrun': 'if [[ "$1" == simctl ]]; then cat "$FAKE/runtimes.json"; else echo 27.3; fi',
                     'xcodebuild': 'echo "$*" >> "$FAKE/downloads"\n' + download}
            for name, body in fakes.items():
                (root / name).write_text('#!/bin/bash\n' + body + '\n')
                (root / name).chmod(0o755)
            result = subprocess.run(['bash', str(TOOLS / 'install_ios_platform.sh')], capture_output=True, text=True,
                                    env={**os.environ, 'PATH': f'{root}:{os.environ["PATH"]}', 'FAKE': temp,
                                         'RETRY_SECONDS': '0'})
            log = root / 'downloads'
            return result, log.read_text().splitlines() if log.exists() else []

    @staticmethod
    def runtime(version, platform='iOS', available=True):
        return {'platform': platform, 'version': version, 'isAvailable': available}

    @classmethod
    def installs(cls, version):
        return f"echo '{json.dumps({'runtimes': [cls.runtime(version)]})}' > \"$FAKE/runtimes.json\""

    def test_present_platform_is_not_downloaded(self):
        result, downloads = self.run_script([self.runtime('27.2'), self.runtime('27.3')])
        self.assertEqual((result.returncode, downloads), (0, []), result.stderr)

    def test_missing_platform_is_downloaded_in_the_exact_version(self):
        for runtimes in ([], [self.runtime('27.2')], [self.runtime('27.3', 'tvOS')],
                         [self.runtime('27.3', available=False)]):
            result, downloads = self.run_script(runtimes, self.installs('27.3'))
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(downloads, ['-downloadPlatform iOS -buildVersion 27.3 -architectureVariant arm64'])

    def test_failed_download_is_retried_then_stops_the_build(self):
        result, downloads = self.run_script([], 'exit 70')
        self.assertEqual(result.returncode, 1)
        self.assertEqual(len(downloads), 3)
        self.assertIn('iOS 27.3 platform is not installed', result.stderr)
        flaky = '[[ $(wc -l < "$FAKE/downloads") -ge 2 ]] || exit 70\n' + self.installs('27.3')
        result, downloads = self.run_script([], flaky)
        self.assertEqual((result.returncode, len(downloads)), (0, 2), result.stderr)

    def test_another_downloaded_version_stops_the_build(self):
        result, _ = self.run_script([], self.installs('27.2'))
        self.assertEqual(result.returncode, 1)


if __name__ == '__main__':
    unittest.main()
