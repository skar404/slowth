"""Check the iOS Safari integration using real source resources."""
import json
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'scripts'))
from prepare_ios_pause_resources import prepare


class PauseResourcesTests(unittest.TestCase):
    def test_overlay_is_repeatable_and_preserves_shared_sources(self):
        source = ROOT / 'WebExt'
        adapter = ROOT / 'iOS/WebPause'
        originals = {name: (source / name).read_bytes() for name in
                     ('manifest.json', 'background.js', 'content/common.js')}
        with tempfile.TemporaryDirectory() as temp:
            bundle = Path(temp)
            prepare(source, adapter, bundle)
            first = {str(p.relative_to(bundle)): p.read_bytes()
                     for p in bundle.rglob('*') if p.is_file()}
            prepare(source, adapter, bundle)
            self.assertEqual(first, {str(p.relative_to(bundle)): p.read_bytes()
                                    for p in bundle.rglob('*') if p.is_file()})
            manifest = json.loads((bundle / 'manifest.json').read_text())
            background = manifest['background']['scripts']
            self.assertEqual(background.count('pause-background.js'), 1)
            self.assertLess(background.index('rules-loader.js'), background.index('pause-background.js'))
            self.assertLess(background.index('pause-background.js'), background.index('background.js'))
            self.assertIn('alarms', manifest['permissions'])
            for script in manifest['content_scripts']:
                self.assertEqual(script['js'].count('pause-policy.js'), 1)
            self.assertIn('ns.pauseSettings(', (bundle / 'content/common.js').read_text())
            self.assertIn('ns.getStateCached(site)', (bundle / 'background.js').read_text())
        self.assertEqual(originals, {name: (source / name).read_bytes() for name in originals})

    def test_monitors_are_stopped_only_by_name(self):
        # stopMonitoring([]) stops every activity, including a running pause's end.
        folders = ('iOS', 'Shared', 'RealtimeShield', 'DeviceActivityIOS', 'ShieldActionIOS',
                   'ShieldConfigIOS', 'PauseActivityIOS')
        calls = [(path.name, line.strip()) for folder in folders
                 for path in (ROOT / folder).rglob('*.swift')
                 for line in path.read_text().splitlines()
                 if 'stopMonitoring(' in line and not line.strip().startswith('//')]
        self.assertEqual(calls, [('BlockingPauseMonitor.swift',
                                  'if !names.isEmpty { stopMonitoring(names) }')])

    def test_category_shield_opens_slowth_like_an_app_shield(self):
        # Shield extensions need Apple's tokens, so check the wiring in the source.
        source = (ROOT / 'ShieldActionIOS/ShieldActionExtension.swift').read_text()
        for kind in ('ApplicationToken', 'ActivityCategoryToken'):
            body = source.split(f': {kind}, completionHandler', 1)[1].split('\n    }\n', 1)[0]
            self.assertIn('openSlowth(action,', body, kind)
            self.assertNotIn('respond(', body, kind)

    def test_first_shared_list_keeps_older_apps(self):
        # AppState needs Apple's frameworks; the pieces it joins have their own tests.
        state = (ROOT / 'Shared/AppState.swift').read_text()
        commit = state.split('func commitGroupedTokens(', 1)[1].split('\n    }\n', 1)[0]
        order = ['legacyApplications(', 'tokens.union(legacy', 'supportsApplicationCount(tokens',
                 'adoptLegacy(legacy)', 'retireLegacyApplications()']
        self.assertEqual(order, sorted(order, key=commit.index))
        welcome = (ROOT / 'iOS/IOSWelcomeView.swift').read_text()
        self.assertNotIn('hasRecordingSelection', welcome)

    def test_changed_integration_anchor_fails_closed(self):
        from prepare_ios_pause_resources import replace_once
        for text in ('missing', 'anchor anchor'):
            with self.assertRaises(ValueError):
                replace_once(text, 'anchor', 'replacement')
