"""Browser releases (chrome-<version>/firefox-<version> tags) must never start the app release."""
from fnmatch import fnmatch
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'scripts'))
from release_tools import automatic  # noqa: E402


def tag_patterns(workflow):
    text = (ROOT / '.github/workflows' / workflow).read_text()
    line = next(line for line in text.splitlines() if line.strip().startswith('tags:'))
    return [p.strip().strip("'\"") for p in line.split('[', 1)[1].rsplit(']', 1)[0].split(',')]


class BrowserReleaseTests(unittest.TestCase):
    def test_browser_and_app_tags_start_different_workflows(self):
        app, browser = tag_patterns('release-tag.yml'), tag_patterns('browser-release.yml')
        for tag in ['chrome-2026.12.1', 'firefox-2026.12.1']:
            self.assertFalse(any(fnmatch(tag, p) for p in app), tag)
            self.assertTrue(any(fnmatch(tag, p) for p in browser), tag)
            with self.assertRaises(RuntimeError):
                automatic.app_tag(tag)
        for tag in ['v2026.12.3', 'v2026.12.3rc1']:
            self.assertTrue(any(fnmatch(tag, p) for p in app), tag)
            self.assertFalse(any(fnmatch(tag, p) for p in browser), tag)
        # The old v-prefixed form is not a release tag any more.
        self.assertFalse(any(fnmatch('chrome-v2026.12.1', p) for p in browser))


if __name__ == '__main__':
    unittest.main()
