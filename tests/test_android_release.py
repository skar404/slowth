"""The Android app (android/) is released and checked on its own."""
from fnmatch import fnmatch
from pathlib import Path
import re
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'scripts'))
from release_tools import automatic, core  # noqa: E402


def tag_patterns(workflow):
    text = (ROOT / '.github/workflows' / workflow).read_text()
    line = next(line for line in text.splitlines() if line.strip().startswith('tags:'))
    return [p.strip().strip("'\"") for p in line.split('[', 1)[1].rsplit(']', 1)[0].split(',')]


class AndroidReleaseTests(unittest.TestCase):
    def test_android_tags_start_only_the_android_workflow(self):
        app, browser = tag_patterns('release-tag.yml'), tag_patterns('browser-release.yml')
        android = tag_patterns('android-release.yml')
        for tag in ['android-2026.12.1', 'android-2027.1.1']:
            self.assertTrue(any(fnmatch(tag, p) for p in android), tag)
            self.assertFalse(any(fnmatch(tag, p) for p in app + browser), tag)
            with self.assertRaises(RuntimeError):
                automatic.app_tag(tag)
        for tag in ['v2026.12.1', 'chrome-2026.12.1', 'firefox-2026.12.1', 'android-v2026.12.1']:
            self.assertFalse(any(fnmatch(tag, p) for p in android), tag)

    def test_version_is_calendar_and_has_a_changelog(self):
        gradle = (ROOT / 'android/app/build.gradle.kts').read_text()
        version = re.search(r'^\s*versionName = "(.*)"$', gradle, re.M).group(1)
        code = re.search(r'^\s*versionCode = (\d+)$', gradle, re.M).group(1)
        self.assertRegex(version, r'^20\d\d\.(?:[1-9]|1[0-2])\.[1-9]\d*$')
        self.assertTrue((ROOT / f'android/fastlane/metadata/android/en-US/changelogs/{code}.txt').exists())

    def test_android_sources_and_workflow_are_public(self):
        self.assertTrue(core.public_path('android/app/src/main/assets/rules.json'))
        self.assertTrue(core.public_path('.github/workflows/android-release.yml'))
        # Build output and signing material never become public, even inside android/.
        self.assertFalse(core.public_path('android/app/build/outputs/apk/release/app.apk'))
        self.assertFalse(core.public_path('android/release.key'))


if __name__ == '__main__':
    unittest.main()
