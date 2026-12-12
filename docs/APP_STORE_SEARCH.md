# App Store search visibility — audit 12 December 2026

Slowth is hard to find in App Store search. The live listing is named
"Slowth: Short Video Blocker" with the subtitle "Less scrolling, more focus".
Competing apps are found under "block reels" and "block shorts", and those
words are in neither field. This audit records the measurements, the metadata
prepared in response and what still has to happen in App Store Connect.

Nothing here changes the app, its version or the published listing.

## Measurements

Positions of Slowth (app 6764140763) in the iTunes Search API, 200 results per
query, no language parameter, 12 December 2026. "–" means not among the returned
results. For "block reels" in the United States the first five API results
matched the first five results of App Store search on apps.apple.com the same
day; deeper positions were not cross-checked, so read them as a trend.

| Storefront | Query | Position | Results returned |
| --- | --- | ---: | ---: |
| US | short video blocker | 1 | 175 |
| US | shorts blocker | 18 | 176 |
| US | feed blocker | 24 | 175 |
| US | block reels | 25 | 173 |
| US | reels blocker | 26 | 183 |
| US | doomscrolling blocker | 28 | 195 |
| US | block shorts | 55 | 164 |
| US | block youtube shorts | 112 | 161 |
| US | block instagram reels | – | 139 |
| US | hide reels | – | 159 |
| US | no reels | – | 172 |
| US | stop doomscrolling | – | 189 |
| GB | block reels | 22 | 168 |
| GB | block shorts | 36 | 163 |
| CA | block reels | 17 | 171 |
| AU | block reels | 20 | 170 |
| IN | block reels | 29 | 189 |
| DE | reels blockieren | 6 | 55 |
| DE | shorts blocker | 17 | 189 |
| FR | bloquer reels | 49 | 82 |
| ES | bloquear reels | – | 73 |
| MX | bloquear reels | – | 73 |
| BR | bloquear reels | – | 72 |
| IT | bloccare reels | – | 59 |
| NL | reels blokkeren | – | 38 |
| PL | blokada rolek | – | 2 |
| TR | reels engelle | – | 30 |
| SE | blockera reels | – | 22 |
| RU | блокировка рилс | – | 10 |
| RU | блокировка шортс | 1 | 9 |
| JP | リール ブロック | – | 177 |
| JP | ショート ブロック | 18 | 190 |
| KR | 릴스 차단 | 61 | 130 |
| KR | 쇼츠 차단 | – | 143 |
| ID | blokir reels | – | 27 |
| TW | 封鎖 Reels | – | 24 |

Repeat the run with `python3 scripts/app_store_search_rank.py` (add
`--csv PATH` to keep a dated log). The script needs network access to
itunes.apple.com.

Searching for the live localized names themselves, same method and day:

| Storefront | Query | Position | Results returned |
| --- | --- | ---: | ---: |
| FR | bloquez les reels (the live French name) | 1 | 65 |
| FR | bloquer les reels | 15 | 83 |
| FR | bloquer reels | 49 | 82 |
| DE | kurzvideos blockieren (the live German name) | 1 | 8 |
| ES | bloquea vídeos cortos (the live Spanish name) | 1 | 3 |
| IT | blocca video brevi (the live Italian name) | 1 | 14 |
| BR | bloqueie vídeos curtos (the live Portuguese name) | 1 | 5 |
| KR | 숏폼 영상 차단 (the live Korean name) | 1 | 199 |
| JP | ショート動画をブロック (the live Japanese name) | 2 | 157 |

## What the results show

- **An exact match with the name puts Slowth first.** Every localized name
  tested ranks first or second for its own phrase. In Korea that is ahead of an
  app with 3,765 ratings, with one Korean rating for Slowth; in France it is
  ahead of apps with 14 and 45 ratings. The same French listing is 15th for
  "bloquer les reels" and 49th for "bloquer reels": the name says "Bloquez les
  Reels", while competing French listings use the infinitive "Bloquer Reels".
- **The live names match phrases that few apps compete for.** "Kurzvideos
  blockieren" returns 8 apps and "bloquea vídeos cortos" 3. Of the first 40
  United States results for "block reels", 32 have "Reels" in the app name.
  Slowth, at 25, is the first app in that list without it apart from one large
  screen-time app. Apps with three ratings or fewer hold places 5, 6, 7, 9, 10,
  11, 12 and 13; Slowth had 7 ratings averaging 4.4 in the United States on the
  same day.
- **A matching name is necessary for the top places, not sufficient.** Three
  apps named "Block Reels & Shorts" with 3 to 10 ratings sit at 27, 29 and 31,
  below Slowth. The listing itself was still named "Slowth - Block Reels" on
  16 September 2026, when it was English-only and had two ratings; it had the
  current name by 25 October.
- **No live localized name contains both "Reels" and "Shorts".** Of the 50
  names, 46 say "short videos" or just "videos". The two French names say
  "Reels"; the Russian and Ukrainian names say "Shorts" in Cyrillic. Competing
  listings use both product names in every storefront checked, for example
  "Bloquear Reels y Shorts", "Blocca Reels e Shorts", "릴스·쇼츠 차단" and
  "リール・ショートをブロック".
- **Words outside the name help only where few apps compete.** Slowth is second
  in the United States for "block tiktok" and twelfth for "instagram reels
  blocker". "tiktok" is in the live English keywords. "instagram" is in none
  of the name, subtitle or keyword fields of the iPhone listing, only in the
  description and in some Mac keyword lists, so how Slowth ranks for it is not
  explained by the fields Apple documents as searchable. For "block reels",
  where 32 apps match in the name, a keyword match leaves it 25th.

Apple says search relevance uses the app name, subtitle, keywords and primary
category, and that downloads, ratings and reviews also affect ranking. A new
name puts Slowth into the group that matches these queries exactly; its place
inside that group still depends on downloads and ratings, so no position is
promised. The change is cheap to test and to undo: one release, measured with
the script above and with App Store Connect analytics.

## What was prepared

`APP_STORE_METADATA.json` now holds name, subtitle, keywords and promotional
text for all 50 localizations, checked by
`scripts/check_app_store_metadata.py` and `tests/test_app_store_metadata.py`.
`APP_STORE_LOCALIZATION.md` lists the values and the rules.

| Field | Live (en-US) | Prepared (en-US) |
| --- | --- | --- |
| Name | Slowth: Short Video Blocker | Slowth: Block Reels & Shorts |
| Subtitle | Less scrolling, more focus | Stop doomscrolling your feed |
| Keywords | not visible outside App Store Connect | blocker,short,video,hide,no,scroll,scrolling,social,media,app,less,screen,time,focus,detox,brainrot |
| Promotional text | none shown | Free and open source. Block Reels and Shorts inside Instagram, YouTube, Facebook and X, or hide them in Safari. No account, no ads, no tracking. Tips are optional. |

- **Names** follow one pattern, `Slowth: ` plus the local phrase for "block
  Reels and Shorts", worded like the current listing or like competing
  listings in that storefront. German is the exception: "Reels blockieren" is
  the phrase most German competitors use and fills the name, so Shorts moves to
  the subtitle.
- **Subtitles** add words the name lacks: the local term for short videos, a
  word for "blocker", or "doomscrolling". They never name another app.
- **Keywords** were rebuilt for every localization. The earlier guidance
  followed App Store Connect Help, which words the limit as 100 bytes; the API
  counts characters. Thirteen non-Latin lists therefore used only 27 to 53 of the
  100 characters (Punjabi 27, Thai 28, Chinese 29, Korean 32, Russian 47,
  Hebrew 53). Keywords still contain no names of other apps or companies; see
  `APP_STORE_LOCALIZATION.md` for the opt-in export that adds them.
- **Promotional text** is new. Reviews of the live listing praise that the app
  is free and simple, while the live description opens with "A Safari extension
  that quietly hides infinite‑scroll feeds" and never says "free". Promotional
  text sits above the description and needs no new version.
- **English description** (`APP_STORE_DESCRIPTION.txt`) was rewritten around
  the three ways to block, including Web apps and widgets, which the live text
  omits. Other localizations keep their live description for now.
- **Mac listing.** Name and subtitle are shared by all platforms of an app, so
  the Mac App Store listing gets the new ones too. Its description is a
  separate, shorter Safari text, and Slowth does not block inside apps on Mac.
  The promotional text and the new description are therefore for the iPhone
  and iPad listing only. The Mac keywords stay as they are for now: the macOS
  export writes keywords only for localizations with their own `keywordsMac`
  list, and this release uploads nothing to the Mac listing beyond the shared
  name and subtitle.

Two details of the live descriptions need attention in the store-operations
project. The descriptions checked (English, Russian and Japanese) still
say "confirmed frames are saved only after explicitly enabling hidden debug
capture", which the README says no longer applies to any build. And the
description sentences are entries of `Localization/Localizable.xcstrings`, so
the localized descriptions appear to be assembled from that catalog and will
not pick up the new English text by themselves.

### Languages that share a storefront

Apple's storefront table lists English (U.K.) as the default or an additional
language of most storefronts, including India, Germany, France, Türkiye and
Poland, and lists Arabic, Chinese, French, Korean, Portuguese (Brazil), Russian,
Spanish (Mexico) and Vietnamese for the United States. App Store optimization
practice treats every language of a storefront as searchable there. That was
not tested here. It is why non-English names keep "Reels" and "Shorts" in Latin
script where local competitors do, and why the English fields are identical in
all four English localizations.

## Product page

Search results show the first three screenshots, so they carry the pitch. The
live iPhone set has four: a logo with "Block distractions in apps & Safari", a
setup checklist ("Set up your focus"), the Apps tab ("Make room for focus") and
a Safari screen. None of the first three captions says Reels, Shorts, Instagram
or YouTube, and the first shows no interface. Guideline 2.3.3 asks for
screenshots that show the app in use.

Suggested order for the screenshot studio. The captions reuse strings that
exist in all 64 website locales (`website/localization/messages/*.json`), so no
new translation is needed; the first headline is the localized app name without
"Slowth: ".

| # | Screen | Headline | Supporting line |
| --- | --- | --- | --- |
| 1 | Apps tab with Instagram and YouTube rows | Block Reels & Shorts | `s3a31df729a6a` Inside your apps · iPhone & iPad |
| 2 | Instagram or YouTube opened in Web apps | `s687b6fe31ab3` Short videos, out of the way | `sd9837d2ef5b1` Choose where the feed ends |
| 3 | Safari settings | `s9e941b334ebd` Also in Safari | `s9e941b334ebd` iPhone, iPad & Mac |
| 4 | Pause with leaves | `s5d876b65f6aa` A pause when you need one | |
| 5 | Screen Time app picker | `sa660e32f0546` Any app you choose | |
| 6 | Privacy screen | `sb50b795fdf12` On your device | `sb50b795fdf12` No account. No tracking. |
| 7 | Setup checklist (current second screenshot) | current caption | |

Keep prices out of screenshots (Guideline 2.3.7). Vendors disagree on whether
Apple reads caption text for ranking; clear captions help conversion either
way.

## Rollout

1. Promotional text can be set on the live iOS version now. Apple's API
   documentation says it can be updated at any time, unlike the other version
   texts.
2. Name and subtitle, shared by iOS and macOS, go out with the next version
   submitted for review, together with the iOS keywords and the English
   description of the iOS version. The Mac keywords stay as they are for now.
   Export with `python3 scripts/check_app_store_metadata.py --export DIR`. The
   United States listing already links to `https://slowth.app/` as developer
   website.
3. If App Review rejects "Reels" or "Shorts" in a name, keep the new subtitle,
   fall back to the live name for that localization and move the two words to
   the start of its keyword list.
4. After the new name is live, change `"name"` in
   `website/localization/schema.json` and the matching assertion in
   `scripts/check_slowth.py`, then regenerate the site.
5. Run `scripts/app_store_search_rank.py` on the day of release and again one
   and four weeks later. In App Store Connect compare impressions and product
   page views from App Store Search, and the conversion rate, for the same
   periods.

## Not verified

- No change was submitted to App Store Connect, so no effect on ranking or
  downloads has been observed.
- Positions come from the iTunes Search API, not from the App Store app.
- Mac App Store search was not measured; the queries cover the iPhone catalog.
- Search volume per query is unknown; Apple Search Ads popularity scores were
  not available.
- Non-English strings were not reviewed by native speakers.
- Whether App Review accepts the new names is decided at submission.

## Sources

- Apple, App Store search: https://developer.apple.com/app-store/search/
- Apple, App Review Guidelines 2.3.3, 2.3.7 and 4.1(c):
  https://developer.apple.com/app-store/review/guidelines/
- Apple, App Store localizations by storefront:
  https://developer.apple.com/help/app-store-connect/reference/app-store-localizations/
- Apple, App Store Connect Help, platform version information (keyword rules,
  "100 bytes", no names of other apps or companies):
  https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information
- Apple, App Store Connect Help, required, localizable and editable
  properties (name and subtitle are app information, shared by an app's
  platforms):
  https://developer.apple.com/help/app-store-connect/reference/app-information/required-localizable-and-editable-properties/
- Apple, App Store Connect API, app store version localizations (promotional
  text can be updated at any time):
  https://developer.apple.com/documentation/appstoreconnectapi/app-store-version-localizations
- Apple Developer Forums, keyword limit reported in characters for Thai:
  https://developer.apple.com/forums/thread/705360
- Appfigures on screenshot captions and search:
  https://appfigures.com/resources/guides/app-store-algorithm-update-2025
- Phiture, ASO trends in 2026:
  https://phiture.com/blog/aso-trends-in-2026/
- Live listing: https://apps.apple.com/app/id6764140763
