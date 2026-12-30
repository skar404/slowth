"""Regression cases that the old metadata checks silently accepted."""
import unittest
import json
from check_slowth import Document, check_seo
from render_slowth import SITE, LOCALES, faq_pairs, noindex, path, url


class SEOTests(unittest.TestCase):
    def setUp(self):
        self.html=(SITE/'index.html').read_text()

    def check(self,html):
        check_seo(Document(html),'en','index','test')

    def test_duplicate_alternate_rejected(self):
        with self.assertRaisesRegex(AssertionError,'duplicate hreflang'):
            self.check(self.html.replace('</head>','<link rel="alternate" hreflang="en" href="https://slowth.app/"></head>'))

    def test_robot_directive_variants_rejected(self):
        for name,content in [('robots','NOINDEX, follow'),('Googlebot','none'),('robots','max-snippet:20, noindex')]:
            with self.subTest(name=name,content=content), self.assertRaisesRegex(AssertionError,'indexing blocked'):
                self.check(self.html.replace('</head>',f'<meta name="{name}" content="{content}"></head>'))

    def test_wrong_download_and_price_rejected(self):
        for old,new in [('"price": "0"','"price": "1"'),('https://apps.apple.com/app/id6764140763','https://example.com/app')]:
            with self.subTest(old=old), self.assertRaises(AssertionError):
                self.check(self.html.replace(old,new))

    def test_edge_script_does_not_hide_or_duplicate_schema(self):
        self.check(self.html.replace('</body>', '<script src="/cdn-cgi/email.js"></script></body>'))

    def test_localized_guide_has_hreflang_cluster_and_tolerates_edge_script(self):
        for locale,name in [('en','block-youtube-shorts.html'),('ru','ru/block-instagram-reels.html')]:
            page=name.split('/')[-1][:-5]
            html=(SITE/name).read_text().replace('</body>','<script src="/cdn-cgi/email.js"></script></body>')
            check_seo(Document(html),locale,page,name)
        with self.assertRaisesRegex(AssertionError,'hreflang cluster'):
            html=(SITE/'block-youtube-shorts.html').read_text()
            check_seo(Document(html.replace('hreflang="ru"','hreflang="ru-RU"')),'en','block-youtube-shorts','test')

    def test_faq_must_match_visible_answer(self):
        body=Document(self.html).scripts[1][1]
        schema=json.loads(body)
        schema['mainEntity'][0]['acceptedAnswer']['text']='Not the visible answer'
        with self.assertRaisesRegex(AssertionError,'FAQ differs'):
            self.check(self.html.replace(body,json.dumps(schema)))

    def test_faq_text_decodes_entities_and_preserves_inline_spacing(self):
        document='<section id="faq"><details><summary>Can I block <b>Reels</b>?</summary><p>Yes &amp; no.</p><p>Read <a href="support.html">support</a>.</p></details></section><details><summary>Language chooser</summary></details>'
        self.assertEqual(faq_pairs(document),[{'question':'Can I block Reels?','answer':'Yes & no. Read support.'}])

    def test_other_languages_are_noindex_and_stay_in_the_menu(self):
        for locale in ['uk','pcm','es-MX']:
            html=(SITE/locale/'index.html').read_text();doc=Document(html)
            check_seo(doc,locale,'index',locale)
            self.assertEqual(doc.select('html')[0]['lang'],locale)
            self.assertTrue(any(a.get('lang')==locale for a in doc.select('a')))
            with self.assertRaisesRegex(AssertionError,'must be noindex'):
                check_seo(Document(html.replace('<meta name="robots" content="noindex">','')),locale,'index',locale)

    def test_regional_english_leads_to_the_main_page(self):
        for page in ['index','privacy']:
            doc=Document((SITE/path('en-GB',page)).read_text());check_seo(doc,'en-GB',page,page)
            self.assertEqual(doc.select('link',rel='canonical')[0]['href'],url('en',page))
            self.assertEqual(doc.select('meta',name='robots'),[])

    def test_home_pages_are_linked_by_their_address(self):
        for name in ['index.html','support.html','ru/index.html','ru/privacy.html','ru/block-youtube-shorts.html','pcm/index.html']:
            links=[a['href'] for a in Document((SITE/name).read_text()).select('a') if 'href' in a]
            self.assertEqual([l for l in links if 'index.html' in l],[],name)
            self.assertIn('/#apps' if '/' not in name else f'/{name.split("/")[0]}/#apps',links,name) if 'privacy' not in name else self.assertIn('/ru/',links)

    def test_schema_has_the_picture_of_the_link_preview(self):
        for locale in ['en','ru']:
            doc=Document((SITE/path(locale,'index')).read_text())
            self.assertEqual(json.loads(doc.scripts[0][1])['image'],doc.select('meta',property='og:image')[0]['content'])

    def test_only_the_english_policy_is_indexed(self):
        self.assertEqual([l for l in LOCALES if not noindex(l,'privacy')],[l for l in LOCALES if l.split('-')[0]=='en'])


if __name__=='__main__':
    unittest.main()
