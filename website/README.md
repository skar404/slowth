# Slowth website

Static HTML/CSS in `website/` in the `skar404/slowth` repository. Production: https://slowth.app/. GitHub Actions publishes only public website files via GitHub Pages.

| Path | Purpose |
| --- | --- |
| `index.html`, `{locale}/index.html` | Product landing page and partner information in 64 app locales |
| `support.html`, `{locale}/support.html` | Localized setup, permissions, pauses, Strict Mode and troubleshooting |
| `privacy.html`, `privacy-*.html`, `{locale}/privacy.html` | Localized policies; all seven historical policy URLs and their text are preserved |
| `sitemap.xml`, `sitemap-<code>.xml` | The index and one sitemap for each language of `INDEXED_LOCALES`: landing, support and guides |
| `SEARCH.md` | Search metadata, crawler observations and post-publication indexing steps |
| `test-cases/` | Redirect to the contribution form on malina.page, preserving query and fragment |

Run an HTTP preview from the repository root:

```sh
python3 -m http.server 8794 --bind 127.0.0.1 --directory website
```

Open http://127.0.0.1:8794/. Home pages are linked as `/` and `/ru/`, so the preview has to start from `website/`. No build step, executable frontend JavaScript, external fonts or analytics are required for the local site. The landing includes descriptive SoftwareApplication and FAQPage JSON-LD. The FAQ schema is generated from its nine visible localized questions and answers, without a separate translation catalog. The redesign was published on 17 November 2026. The production domain uses Cloudflare proxying in front of GitHub Pages, with Full (strict) TLS and Cloudflare HTTP traffic analytics. Cloudflare may inject edge features such as email-address decoding into production responses.

## How-to guides

`block-youtube-shorts.html` and `block-instagram-reels.html` (`/{locale}/…` outside English) are localized page types like Support and Privacy: `PAGES` in `render_slowth.py` lists them, templates live in `localization/templates/guides/`, strings are in `source.json` and every catalog, and each page has a self-canonical URL and an hreflang cluster. App control names in the guides follow the app’s own `Localization/Localizable.xcstrings` labels. The landing footer links to the guide in the same language.

## Landing additions (December 2026)

- Hero scene: Reels, Shorts and short videos are crossed out, a chat with friends stays. It is an image of the idea, not of an app screen: on iPhone Slowth briefly blocks the whole app. HTML, inline SVG and CSS only; plays once, `prefers-reduced-motion` shows the final frame.
- “A quick reply. A long walk.” (`#family`): a parent and a teen agree on blocking together. The picture is the real Apps screen with two messages over it; no drawn or generated people or scenes here. Never describe it as parental control: access is granted with `.individual` and each person can turn it off.
- Supported-app chips in `#apps` (brand names, not translated, `translate="no"`). Snapchat and TikTok are blocked as whole apps; their short videos are not recognized inside the app. Icons are small copies in `img/optimized/apps/`.
- Captions inside both scenes are translated and may wrap: the scenes grow with the text. After changing them, check every locale at 390, 600, 768 and 1440 px.
- “The quiet math” table: daily minutes → days per year. Pure arithmetic (minutes × 365 ÷ 1,440), no external survey.
- “Screen Time App Limits vs Slowth” table; on narrow screens rows become cards using `data-label`.

- Chrome Web Store and Firefox Add-ons badges next to the App Store badge, and a “Slowth for Chrome and Firefox” section (`#browsers`). Both browser badges are our own CSS buttons, styled after the black App Store badge; `img/browser-stores/` holds unmodified browser icons, served locally. Minimum versions come from `BrowserExtensions/*/target.json`.

## Content sources

Copy was checked on 17 November 2026 against the public US App Store listing (`2026.11.1`) and Release paths in Slowth source at `4cbd53e` (build 34). These are separate observations; matching the marketing version does not identify the uploaded binary.

- Store: https://apps.apple.com/app/id6764140763
- Source: https://github.com/skar404/slowth
- Funding request: https://github.com/skar404/slowth/blob/main/BUDGET.md
- Author/contact: the public `funding.json` manifest.
- App guidance: `Shared/HowItWorksSheet.swift`, `Shared/RealtimeBlockingBetaSheet.swift`, `Shared/SharedStore.swift`, `iOS/Blocking/BlockingRules.swift` and `RealtimeShield/SampleHandler.swift`.

The store description lists YouTube Shorts and Instagram Reels/Stories. Current source explicitly names Facebook Reels/Stories and short videos on X. The maintainer confirmed recognition across social apps; the landing describes this screen-based behavior and its fallibility, separately from whole-app blocking. Capture/export code is DEBUG-only; the public store description contains older debug-capture wording. The site explains Release handling and preserves the policy text unchanged.

Android is research/prototype scope in a proposed grant, not an available product. Build verification is proposed work, not a completed audit.

## Images

`img/optimized/` contains responsive WebP assets with JPEG fallbacks for screenshots and the mascot. All image elements have intrinsic dimensions. The hero is eager/high-priority; lower screenshots are lazy. The iPhone bezel preserves transparency and uses a PNG fallback.

The iPhone screens were freshly captured on 17 November 2026 from the current local iOS build, in English, on the dedicated iPhone 17 Pro Max simulator. They show setup, the updated Apps/monitoring interface, and Safari. The existing screenshot presentation mode supplies sample app rows and monitoring state; these are captures rendered by the app, not evidence of live Screen Time or ReplayKit operation. Full 1320 × 2868 screen images sit inside the existing iPhone bezel without advertising headings or backgrounds.

The Mac section is text-only at the user's request. It explains Safari support without a screenshot or illustrative window. The iPhone screenshot fixture uses the existing bundled service icons so Instagram, YouTube and TikTok are recognizable; this change is limited to the DEBUG simulator presentation branch and does not alter Release behavior. See `img/optimized/provenance.json` for the latest iOS capture hashes and the retained Apple resource license for the frame.

Historical image URLs remain intact, but the page no longer loads the old iPhone gallery or Mac posters.

`img/social-preview.jpg` is a 1200 × 630 link preview built from the home hero (December 2026). Open Graph metadata uses the identical `img/social-preview-140975f2c153.jpg` copy; the earlier `social-preview-3ba1ba653cd8.jpg` stays for links already shared so link-preview services fetch the updated artwork under a new URL. When replacing the artwork, update this fingerprinted copy, both landing/support templates and `image` in `localization/schema.json`, then regenerate the localized pages. Canonical/Open Graph URLs use the production domain; the published assets use these URLs.

## Checks

- Verify links and anchors, one H1 per page, image dimensions/alt text and responsive source candidates.
- `python3 scripts/render_slowth.py --check` verifies all generated pages; `python3 scripts/check_slowth.py` checks routes, translations, links, SEO metadata and preservation of the original policy text. The older `render_privacy.py --check` entry point checks all 64 privacy pages.
- Preview at 375, 768 and 1440 CSS pixels; inspect navigation, screenshots, FAQ disclosures, focus and overflow. Check all policy languages, especially Arabic RTL.
- Measure cold navigation consistently; a cached Resource Timing entry with zero bytes is not an empty resource. Safari versions without `layout-shift` observation cannot supply CLS.

Run `python3 scripts/test_slowth_seo.py` for SEO regression cases. After deployment, `python3 scripts/check_slowth_live.py` reads all 320 production pages, the sitemap and robots.txt, checking HTTP status, indexing directives, canonical/hreflang and SoftwareApplication. This does not prove Googlebot access or indexing.

See `REVIEW.md` for the current review result and remaining browser checks.

## Localization

The locale registry matches all **64 `appLanguages` entries** in the app’s `Localization/locales.json`, including regional variants. Each has a landing page, Support, Privacy and two how-to guides: **320 pages**. Search engines get the ten languages of `INDEXED_LOCALES` in `scripts/render_slowth.py`; the others stay on the site and in the menu, but are `noindex` and out of the sitemaps and hreflang. To bring one back, add its code and render. The contribution form in `test-cases/` is a separate tool and is unchanged.

English retains `/`, `/support.html` and `/privacy.html`. Other landing pages use `/{locale}/`. Existing Arabic, German, Mexican Spanish, French, Hindi and Japanese privacy URLs remain stable; the switcher and hreflang point to those original paths.

Edit `localization/messages/{locale}.json` for translations. English source strings and their formats are in `localization/source.json`; shared HTML is in `localization/templates/`, with structured data in `localization/schema.json`. `privacy-content.json` remains the source of the seven existing policies and overrides those policy paragraphs during generation. Add new strings consistently to source, templates and every message catalog; generation fails on missing or obsolete keys.

```sh
python3 scripts/render_slowth.py
python3 scripts/render_slowth.py --check
python3 scripts/check_slowth.py
# Optional parity check against an app checkout:
python3 scripts/check_slowth.py --app-locales /path/to/mini-block/Localization/locales.json
```

Translations were prepared with machine assistance, with editorial corrections to Russian, headlines, navigation, operational wording and translation artifacts. Nigerian Pidgin was authored separately. App terminology was reused where available. This is not a claim of professional native-speaker or legal review in 64 locales. English regional variants deliberately share the English copy. Screenshots and the official App Store badge retain their original English artwork; image alternative text is localized.

The language chooser uses native HTML details/links, preserves the current page type and needs no JavaScript, cookies, translation API or automatic redirection. Its look and order are the same as on malina.page: the ten main languages, Russian the last of them, then the others by name; a click outside closes it. Arabic, Egyptian Arabic, Hebrew, Shahmukhi Punjabi and Urdu use RTL layout. Each page has a self-canonical URL and alternate links for the 61 locales supported by Google, plus English x-default. The `fil`, `pcm` and `yue` pages remain available through the language chooser and sitemap with their original HTML language codes; their ISO 639-3 codes are omitted from search hreflang annotations. Supported locale pages link reciprocally.


## Website-only CI

PRs and pushes to main that change only `website/**`, the explicitly listed
website scripts in `scripts/ci_scope.py`, or the site/CI-routing workflows and their classifier tests run
website generation, localization/link/SEO checks and SEO regression tests on
Linux. The required `check` context requires those checks to pass; Xcode and
WebKit jobs are skipped. The separate Website workflow still builds and deploys
GitHub Pages.

Mixed app/site changes, shared app locales, release workflows/build tooling,
manual runs, unknown diffs and file type changes retain full app checks. Changes
to `.github/workflows/ci.yml`, `scripts/ci_scope.py` and `tests/test_ci_scope.py`
run the classifier/gate tests plus website checks without Xcode. The existing root README-only PR exception is preserved. Rename detection
is disabled so both the old and new paths participate in classification.
