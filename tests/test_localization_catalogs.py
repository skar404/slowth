"""Regression checks for gates: missing translations and corrupt compiled plurals."""
import copy
import json
import plistlib
import re
import sys
import tempfile
import unittest
from unittest.mock import patch
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'scripts'))
from verify_localization_catalogs import FALLBACK_POLICY, arguments, load_catalogs, supported_locales, verify_catalog, verify_fallback_policy
from verify_localization_bundles import verify_table


def unit(value):
    return {'stringUnit': {'state': 'translated', 'value': value}}


FALLBACK_FIXTURE = {'locales': ['fr'], 'tables': {'Interface': ['Choose %@']}}


class LocalizationTests(unittest.TestCase):
    def test_web_apps_strings_are_registered(self):
        catalog = load_catalogs()['WebApps']
        root = Path(__file__).resolve().parents[1]
        sources = [*root.glob('iOS/WebApps/*.swift'),
                   root / 'iOS/Views/SafariSettingsSections.swift',
                   root / 'iOS/BroadcastPickerView.swift',
                   root / 'Shared/ContentView_iOS.swift']
        pattern = re.compile(r'String\(localized:\s*"((?:\\.|[^"\\])*)",\s*table:\s*"WebApps"')
        keys = {json.loads('"' + match[1] + '"')
                for source in sources for match in pattern.finditer(source.read_text())}
        self.assertGreater(len(keys), 20)
        for key in keys:
            self.assertIn(key, catalog['strings'], key)

    def test_guide_and_picker_strings_are_registered(self):
        # A well-formed catalog can still omit a newly added Swift source key.
        # These screens previously showed English-only category instructions.
        catalogs = load_catalogs()
        root = Path(__file__).resolve().parents[1]
        pattern = re.compile(r'(?:String\(localized:\s*|AppLocalization\.string\()'
                             r'"((?:\\.|[^"\\])*)"(?:,\s*table:\s*"([^"]+)")?')
        for source in ['Shared/HowItWorksSheet.swift', 'iOS/FamilyActivityPickerHost.swift']:
            for match in pattern.finditer((root / source).read_text()):
                key = json.loads('"' + match[1] + '"')
                table = match[2] or 'Localizable'
                self.assertIn(key, catalogs[table]['strings'], (source, table, key))

    def test_insights_strings_are_registered(self):
        # Insights screens and the Screen Time report extension use their own keys.
        catalogs = load_catalogs()
        root = Path(__file__).resolve().parents[1]
        checks = [('iOS/Insights/InsightsViews.swift', r'insightsText\(\s*', 'Interface'),
                  ('InsightsReportIOS/InsightsReportExtension.swift', r'(?<![A-Za-z])text\(\s*', 'InsightsReport')]
        interpolation = re.compile(r'\\\(([^()]*(?:\([^()]*\))?[^()]*)\)')
        for source, prefix, table in checks:
            text = (root / source).read_text()
            pattern = re.compile(prefix + r'"((?:\\.|[^"\\])*)"')
            literal = re.compile(r'String\(localized:\s*"((?:\\.|[^"\\])*)",\s*table:\s*"%s"' % table)
            keys = [m[1] for m in pattern.finditer(text)] + [m[1] for m in literal.finditer(text)]
            self.assertGreater(len(keys), 10, source)
            for raw in keys:
                key = interpolation.sub(lambda m: '%@' if 'change' in m[1] or 'value' in m[1] else '%lld', raw)
                self.assertIn(key, catalogs[table]['strings'], (source, key))

    def test_all_shipping_catalogs(self):
        catalogs = load_catalogs()
        locales = supported_locales(catalogs)
        registry = json.loads((Path(__file__).resolve().parents[1] / 'Localization/locales.json').read_text())
        self.assertEqual(locales, set(registry['appLanguages']))
        verify_fallback_policy(catalogs, locales)
        for name, catalog in catalogs.items():
            verify_catalog(catalog, locales, name)
        untranslated = [(name, key) for name, catalog in catalogs.items()
                        for key, entry in catalog['strings'].items()
                        if entry.get('shouldTranslate') is False]
        self.assertEqual(untranslated, [('Localizable', '%@')],
                         'Visible UI copy must not bypass localization checks')

    def fallback_catalog(self):
        return {'sourceLanguage': 'en', 'strings': {
            'Choose %@': {'localizations': {'en': unit('Choose %@'), 'ru': unit('Выберите %@')}},
            'Existing': {'localizations': {'en': unit('Existing'), 'ru': unit('Существующий'), 'fr': unit('Existant')}}}}

    @patch.dict(FALLBACK_POLICY, FALLBACK_FIXTURE, clear=True)
    def test_fallback_is_limited_to_listed_keys_tables_and_locales(self):
        catalog = self.fallback_catalog()
        locales = {'en', 'ru', 'fr'}
        verify_catalog(catalog, locales, 'Interface')
        for table, key, locale in [('Other', None, None), ('Interface', 'Existing', 'fr'),
                                   ('Interface', 'Choose %@', 'ru'), ('Interface', 'Choose %@', 'en')]:
            bad = copy.deepcopy(catalog)
            if key:
                del bad['strings'][key]['localizations'][locale]
            with self.assertRaises(AssertionError):
                verify_catalog(bad, locales, table)

    @patch.dict(FALLBACK_POLICY, FALLBACK_FIXTURE, clear=True)
    def test_fallback_still_checks_present_translations(self):
        for replacement in [unit(''), unit('Choisir %lld'),
                            {'stringUnit': {'state': 'new', 'value': 'Choisir %@'}}]:
            catalog = self.fallback_catalog()
            catalog['strings']['Choose %@']['localizations']['fr'] = replacement
            with self.assertRaises(AssertionError):
                verify_catalog(catalog, {'en', 'ru', 'fr'}, 'Interface')

    @patch.dict(FALLBACK_POLICY, FALLBACK_FIXTURE, clear=True)
    def test_fallback_policy_rejects_deleted_keys_and_changed_english(self):
        catalogs = load_catalogs()
        locales = supported_locales(catalogs)
        table = next(iter(FALLBACK_POLICY['tables']))
        key = FALLBACK_POLICY['tables'][table][0]
        bad = copy.deepcopy(catalogs)
        del bad[table]['strings'][key]
        with self.assertRaises(AssertionError):
            verify_fallback_policy(bad, locales)
        catalogs[table]['strings'][key]['localizations']['en'] = unit('Changed source')
        with self.assertRaises(AssertionError):
            verify_fallback_policy(catalogs, locales)

    @patch.dict(FALLBACK_POLICY, FALLBACK_FIXTURE, clear=True)
    def test_compiled_fallback_accepts_omission_or_exact_english_only(self):
        catalog = self.fallback_catalog()
        locales = {'en', 'ru', 'fr'}
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for locale in locales:
                folder = root / f'{locale}.lproj'
                folder.mkdir()
                values = {key: entry['localizations'][locale]['stringUnit']['value']
                          for key, entry in catalog['strings'].items() if locale in entry['localizations']}
                (folder / 'Interface.strings').write_bytes(plistlib.dumps(values))
            verify_table(root, 'Interface', catalog, locales)
            path = root / 'fr.lproj/Interface.strings'
            for value in ['Choose %@', '', 'Choose %lld', 'Unreviewed translation']:
                path.write_bytes(plistlib.dumps({'Existing': 'Existant', 'Choose %@': value}))
                if value == 'Choose %@':
                    verify_table(root, 'Interface', catalog, locales)
                else:
                    with self.assertRaises(AssertionError):
                        verify_table(root, 'Interface', catalog, locales)
            # Once a real translation exists, omission and English are forbidden.
            catalog['strings']['Choose %@']['localizations']['fr'] = unit('Choisir %@')
            for values in [{'Existing': 'Existant'}, {'Existing': 'Existant', 'Choose %@': 'Choose %@'}]:
                path.write_bytes(plistlib.dumps(values))
                with self.assertRaises(AssertionError):
                    verify_table(root, 'Interface', catalog, locales)
            path.write_bytes(plistlib.dumps({'Existing': 'Existant', 'Choose %@': 'Choisir %@'}))
            verify_table(root, 'Interface', catalog, locales)

    def test_argument_reordering_but_not_type_changes(self):
        self.assertEqual(arguments('%@ %lld %%'), arguments('%2$lld %1$@ %%'))
        self.assertNotEqual(arguments('%lld'), arguments('%@'))
        self.assertNotEqual(arguments('%@ %@'), arguments('%1$@ %1$@'))

    def test_bad_translations_are_rejected(self):
        valid = {'sourceLanguage': 'en', 'strings': {'%lld left': {'localizations': {'en': unit('%lld left'), 'ru': unit('Осталось %lld')}}}}
        for replacement in [unit(''), unit('Осталось %@'), {'stringUnit': {'state': 'new', 'value': 'Осталось %lld'}}, {'variations': {'plural': {'one': unit('%lld')}}}]:
            bad = copy.deepcopy(valid)
            bad['strings']['%lld left']['localizations']['ru'] = replacement
            with self.assertRaises(AssertionError):
                verify_catalog(bad, {'en', 'ru'}, 'Interface')
        del valid['strings']['%lld left']['localizations']['ru']
        with self.assertRaises(AssertionError):
            verify_catalog(valid, {'en', 'ru'}, 'Interface')

    def test_compiled_plural_values_are_checked(self):
        catalog = {'sourceLanguage': 'en', 'strings': {'%lld minutes': {'localizations': {'en': {'variations': {'plural': {'one': unit('%lld minute'), 'other': unit('%lld minutes')}}}}}}}
        verify_catalog(catalog, {'en'}, 'Interface')
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'en.lproj').mkdir()
            path = root / 'en.lproj/Interface.stringsdict'
            data = {'%lld minutes': {'NSStringLocalizedFormatKey': '%#@count@', 'count': {'NSStringFormatSpecTypeKey': 'NSStringPluralRuleType', 'NSStringFormatValueTypeKey': 'lld', 'one': '%lld minute', 'other': '%lld minutes'}}}
            path.write_bytes(plistlib.dumps(data))
            verify_table(root, 'Interface', catalog, {'en'})
            data['%lld minutes']['count']['other'] = 'wrong'
            path.write_bytes(plistlib.dumps(data))
            with self.assertRaises(AssertionError):
                verify_table(root, 'Interface', catalog, {'en'})

    def test_english_fallback_and_wrong_punjabi_script_are_rejected(self):
        key = 'Start screen recording'
        catalog = {'sourceLanguage': 'en', 'strings': {key: {'localizations': {
            'en': unit(key), 'pa': unit('ਸਕ੍ਰੀਨ ਰਿਕਾਰਡਿੰਗ ਸ਼ੁਰੂ ਕਰੋ')
        }}}}
        verify_catalog(catalog, {'en', 'pa'}, 'Interface')
        for value in [key, 'سکرین ریکارڈنگ شروع کرو']:
            catalog['strings'][key]['localizations']['pa'] = unit(value)
            with self.assertRaises(AssertionError):
                verify_catalog(catalog, {'en', 'pa'}, 'Interface')


if __name__ == '__main__':
    unittest.main()
