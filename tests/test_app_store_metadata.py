"""App Store listing metadata stays within Apple's limits and searchable."""
import copy
import importlib.util
import json
from pathlib import Path
import contextlib
import csv
import io
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]


def load(name):
    spec = importlib.util.spec_from_file_location(name, ROOT / 'scripts' / f'{name}.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


metadata_check = load('check_app_store_metadata')
search_rank = load('app_store_search_rank')


class MetadataTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.metadata, cls.locales, cls.description = metadata_check.load()

    def problems(self, locale='en-US', **changes):
        metadata = copy.deepcopy(self.metadata)
        metadata['locales'][locale].update(changes)
        return metadata_check.validate(metadata, self.locales, self.description)

    def test_published_metadata_is_valid_for_every_app_store_localization(self):
        self.assertEqual(metadata_check.validate(self.metadata, self.locales, self.description), [])
        self.assertEqual(set(self.metadata['locales']), set(self.locales))
        self.assertEqual(len(self.locales), 50)

    def test_review_table_matches_metadata(self):
        document = metadata_check.TABLE.read_text(encoding='utf-8')
        self.assertEqual(metadata_check.with_table(document, metadata_check.table(self.metadata)), document)

    def test_every_name_carries_the_searched_terms(self):
        # The listing was invisible for "block reels" while its names said "short videos".
        native = {'ar-SA': ('ريلز', 'شورتس'), 'he': ('רילס', 'שורטס'), 'ja': ('リール', 'ショート'),
                  'ko': ('릴스', '쇼츠'), 'ru': ('рилс', 'шортс'), 'uk': ('рілс', 'шортс'),
                  'ur-PK': ('ریلز', 'شارٹس')}
        for locale, entry in self.metadata['locales'].items():
            with self.subTest(locale=locale):
                reels, shorts = native.get(locale, ('Reels', 'Shorts'))
                self.assertIn(reels, entry['name'])
                # German keeps the exact phrase "Reels blockieren" and names Shorts in the subtitle.
                self.assertIn(shorts, entry['name'] if locale != 'de-DE' else entry['subtitle'])

    def test_limits_count_characters_not_bytes(self):
        thai = 'ก' * 100
        self.assertEqual(metadata_check.length(thai), 100)
        self.assertEqual(len(thai.encode('utf-8')), 300)
        self.assertEqual(self.problems('th', keywords=thai), [])
        self.assertIn('th.keywords: 101 characters, limit 100', self.problems('th', keywords='ก' * 101))
        # Characters outside the Basic Multilingual Plane take two UTF-16 units.
        self.assertEqual(metadata_check.length('😀'), 2)

    def test_field_limits_are_enforced(self):
        self.assertIn('en-US.name: 31 characters, limit 30', self.problems(name='Slowth: ' + 'x' * 23))
        self.assertIn('en-US.subtitle: 31 characters, limit 30', self.problems(subtitle='y' * 31))
        self.assertIn('en-US.promotionalText: 171 characters, limit 170', self.problems(promotionalText='z' * 171))
        self.assertIn('description: 4001 characters, limit 4000',
                      metadata_check.validate(self.metadata, self.locales, 'd' * 4001))

    def test_keywords_do_not_waste_characters(self):
        cases = {
            'short,short': "duplicate keyword 'short'",
            'short, video': 'empty keyword or space next to a comma',
            'short,,video': 'empty keyword or space next to a comma',
            'short,reels': "'reels' repeats name/subtitle word 'reels'",
            'short,feed blocker': "'feed blocker' repeats name/subtitle word 'feed'",
            'short,slowth app': "the app name is indexed already; drop 'slowth app'",
        }
        for keywords, message in cases.items():
            with self.subTest(keywords=keywords):
                self.assertIn('en-US.keywords: ' + message, self.problems(keywords=keywords))

    def test_names_and_subtitles_reject_prices_and_a_missing_brand_prefix(self):
        self.assertIn("en-US.subtitle: price wording 'free' is not allowed here",
                      self.problems(subtitle='Free Reels blocker'))
        self.assertIn("de-DE.name: price wording 'kostenlos' is not allowed here",
                      self.problems('de-DE', name='Slowth: kostenlos blocken'))
        self.assertEqual(self.problems(subtitle='Distraction-free feeds'), [])
        self.assertTrue(any(p.startswith('en-US.name: must start with') for p in self.problems(name='Block Reels')))

    def test_locale_set_must_match_the_app_store_registry(self):
        metadata = copy.deepcopy(self.metadata)
        metadata['locales']['xx'] = metadata['locales'].pop('ru')
        problems = metadata_check.validate(metadata, self.locales, self.description)
        self.assertIn('locales: missing ru', problems)
        self.assertIn('locales: not an App Store localization: xx', problems)

    def test_text_hygiene(self):
        self.assertIn('en-US.subtitle: leading or trailing whitespace', self.problems(subtitle='Stop doomscrolling '))
        self.assertIn('en-US.promotionalText: not NFC-normalized', self.problems(promotionalText='Café'))
        self.assertIn('en-US.promotionalText: control or unassigned character', self.problems(promotionalText='a\nb'))

    def test_keywords_name_no_other_app_or_company(self):
        # App Store Connect Help: names of other apps or companies aren't allowed in keywords.
        message = "'instagram' names another app or company; list it in serviceNames"
        self.assertIn('en-US.keywords: ' + message, self.problems(keywords='short,instagram'))
        self.assertIn("en-US.keywordsMac: 'YouTube' names another app or company; list it in serviceNames",
                      self.problems(keywordsMac='safari,YouTube'))
        # A name listed by any localization is recognized in every localization.
        self.assertIn("th.keywords: 'инстаграм' names another app or company; list it in serviceNames",
                      self.problems('th', keywords='ซ่อน,инстаграм'))
        for locale, entry in self.metadata['locales'].items():
            with self.subTest(locale=locale):
                self.assertTrue(entry.get('serviceNames'))

    def test_service_names_replace_the_least_important_keywords(self):
        fit = metadata_check.with_service_names
        self.assertEqual(fit('a,b,c', 'x,y'), 'a,b,c,x,y')
        head = ','.join(['keyword'] * 12)                      # 95 characters
        self.assertEqual(fit(head + ',tail', 'service'), ','.join(['keyword'] * 11) + ',service')
        for locale, entry in self.metadata['locales'].items():
            with self.subTest(locale=locale):
                combined = fit(entry['keywords'], entry['serviceNames'])
                self.assertLessEqual(metadata_check.length(combined), 100)
                services = entry['serviceNames'].split(',')
                self.assertEqual(combined.split(',')[-len(services):], services)
                kept = combined.split(',')[:-len(services)]
                self.assertEqual(kept, entry['keywords'].split(',')[:len(kept)])
                self.assertGreaterEqual(len(kept), 5)

    def test_export_writes_fastlane_layout(self):
        with tempfile.TemporaryDirectory() as folder:
            metadata_check.export(self.metadata, self.description, folder)
            english = Path(folder) / 'en-US'
            self.assertEqual((english / 'name.txt').read_text(encoding='utf-8'), 'Slowth: Block Reels & Shorts\n')
            self.assertEqual((english / 'keywords.txt').read_text(encoding='utf-8'),
                             self.metadata['locales']['en-US']['keywords'] + '\n')
            self.assertNotIn('instagram', (english / 'keywords.txt').read_text(encoding='utf-8'))
            self.assertEqual((english / 'support_url.txt').read_text(encoding='utf-8'), 'https://slowth.app/support.html\n')
            self.assertEqual((english / 'marketing_url.txt').read_text(encoding='utf-8'), 'https://slowth.app/\n')
            self.assertTrue((english / 'description.txt').read_text(encoding='utf-8').startswith('Block Reels, Shorts'))
            self.assertEqual((english / 'promotional_text.txt').read_text(encoding='utf-8'),
                             self.metadata['locales']['en-US']['promotionalText'] + '\n')
            # Other localizations keep their current store description.
            self.assertFalse((Path(folder) / 'ru' / 'description.txt').exists())
            self.assertEqual(len(list(Path(folder).iterdir())), 50)
        with tempfile.TemporaryDirectory() as folder:
            metadata_check.export(self.metadata, self.description, folder, platform='macos', service_names=True)
            keywords = (Path(folder) / 'en-US' / 'keywords.txt').read_text(encoding='utf-8').strip().split(',')
            self.assertEqual(keywords[:2], ['blocker', 'safari'])
            self.assertEqual(keywords[-4:], ['instagram', 'youtube', 'tiktok', 'facebook'])
            # In-app blocking is not on Mac: its listing keeps its own promotional text and description.
            self.assertEqual(sorted(path.name for path in (Path(folder) / 'en-US').iterdir()),
                             ['keywords.txt', 'marketing_url.txt', 'name.txt', 'subtitle.txt', 'support_url.txt'])
            # Without keywordsMac a Mac localization keeps its live keywords: the iOS list is not reused.
            self.assertEqual(sorted(path.name for path in (Path(folder) / 'ru').iterdir()),
                             ['marketing_url.txt', 'name.txt', 'subtitle.txt', 'support_url.txt'])
            with_mac_keywords = sorted(locale for locale, entry in self.metadata['locales'].items()
                                       if 'keywordsMac' in entry)
            self.assertEqual(sorted(path.parent.name for path in Path(folder).glob('*/keywords.txt')),
                             with_mac_keywords)

    def test_metadata_file_is_stable_json(self):
        text = metadata_check.METADATA.read_text(encoding='utf-8')
        self.assertEqual(json.dumps(json.loads(text), ensure_ascii=False, indent=2) + '\n', text)


class SearchRankTests(unittest.TestCase):
    def test_position_is_one_based_and_absent_apps_are_reported(self):
        payload = {'resultCount': 3, 'results': [
            {'trackId': 1, 'trackName': 'First'}, {'trackId': search_rank.APP_ID, 'trackName': 'Slowth'},
            {'trackId': 3, 'trackName': 'Third'}]}
        self.assertEqual(search_rank.summarize(payload), (2, 3, ['First', 'Slowth', 'Third']))
        self.assertEqual(search_rank.summarize({'results': payload['results'][:1]}), (None, 1, ['First']))
        self.assertEqual(search_rank.summarize({}), (None, 0, []))

    def test_queries_are_encoded_and_unique(self):
        self.assertEqual(search_rank.search_url('us', 'block reels'),
                         'https://itunes.apple.com/search?term=block+reels&country=us&entity=software&limit=200')
        self.assertIn('term=%D0%B1%D0%BB%D0%BE%D0%BA', search_rank.search_url('ru', 'блокировка рилс'))
        self.assertEqual(len(set(search_rank.QUERIES)), len(search_rank.QUERIES))

    def test_run_appends_dated_rows_and_survives_a_failed_request(self):
        found = {'results': [{'trackId': 1, 'trackName': 'First'},
                             {'trackId': search_rank.APP_ID, 'trackName': 'Slowth'}]}

        def fetch(country, term):
            if country == 'xx':
                raise OSError('offline')
            return found if term == 'block reels' else {'results': found['results'][:1]}

        queries = [('us', 'block reels'), ('xx', 'block reels'), ('ru', 'блокировка рилс')]
        with tempfile.TemporaryDirectory() as folder, \
                patch.object(search_rank, 'QUERIES', queries), \
                patch.object(search_rank, 'fetch', fetch), \
                contextlib.redirect_stdout(io.StringIO()) as output, \
                contextlib.redirect_stderr(io.StringIO()) as errors:
            log = Path(folder) / 'not-created-yet' / 'rank.csv'
            for _ in range(2):
                self.assertEqual(search_rank.main(['--csv', str(log), '--delay', '0']), 0)
            with log.open(newline='', encoding='utf-8') as stream:
                rows = list(csv.reader(stream))
        self.assertEqual([row[1:] for row in rows],
                         [['us', 'block reels', '2', '2'], ['ru', 'блокировка рилс', '', '1']] * 2)
        self.assertRegex(rows[0][0], r'^\d{4}-\d{2}-\d{2}$')
        self.assertIn('#2', output.getvalue())
        self.assertIn('not in first 1', output.getvalue())
        self.assertIn('xx  block reels: request failed (offline)', errors.getvalue())


if __name__ == '__main__':
    unittest.main()
