# Slowth for Firefox: AMO submission

How to publish the Firefox build on addons.mozilla.org (AMO), with the listing
text ready to paste. Build details: [../README.md](../README.md#firefox).

## Before uploading

```sh
cd BrowserExtensions
npm test
npm run build:firefox                  # dist/slowth-firefox-<version>.zip
npx web-ext lint -s dist/firefox       # 0 errors; 1 known warning, see reviewer notes
```

The version comes from `Firefox/target.json` and is independent of the app
release. AMO never accepts the same version twice, so every upload needs a new
version there and a `firefox-<version>` tag (see `../README.md`, Releases).

## Publishing

1. Sign in at https://addons.mozilla.org/developers/ with a Mozilla account
   that has two-step authentication on, and accept the distribution agreement.
2. **Submit a New Add-on** → **On this site** → upload the zip.
3. Choose **On this site** (listed). An unlisted ("On your own") version gets
   no public page, icon or screenshots on AMO.
4. Build tools question: **Yes** (the package is assembled by `build.mjs`), so
   AMO asks for source code. Upload the archive made from the release tag:

   ```sh
   git archive --format=zip --prefix=slowth-firefox-<version>-source/ \
     -o slowth-firefox-<version>-source.zip firefox-<version> \
     WebExt BrowserExtensions LICENSE
   ```

   Build instructions for the reviewer are in `BrowserExtensions/README.md`
   (`node BrowserExtensions/build.mjs firefox`, Node.js 22, no npm packages).
   Nothing is minified, bundled or transpiled.
5. Fill in the listing below and submit.

Later versions can be submitted from the command line with API credentials
from https://addons.mozilla.org/developers/addon/api/key/:

```sh
npx web-ext sign -s dist/firefox --channel=listed \
  --api-key="$AMO_JWT_ISSUER" --api-secret="$AMO_JWT_SECRET"
```

The add-on ID `slowth@malina.page` is permanent once published; never change it.

## Listing

- **Name:** Slowth
- **Summary:** Block YouTube Shorts, Instagram Reels, TikTok and endless feeds on eight sites. Per-site controls and a 24-hour Strict mode. No account, no ads, no tracking.
- **Categories:** Social & Communication; Other
- **Tags:** productivity, focus, youtube, instagram, tiktok, shorts, reels
- **License:** GNU General Public License v3.0 only
- **Homepage:** https://slowth.app
- **Support site:** https://slowth.app/support.html
- **Support email:** denis@malina.page
- **Screenshots:** the popup and the blocked-site page, 1280×800.

**Description:**

> Infinite scroll isn't broken. It's working exactly as designed. Slowth is the patch.
>
> Slowth filters short videos and endless feeds on YouTube, Instagram, TikTok, Facebook, X, Threads, Reddit and LinkedIn, or blocks a whole site when you want a firmer boundary.
>
> WHAT YOU CAN FILTER
> • YouTube: block Shorts, hide the Home feed, turn off autoplay and suggested videos
> • Instagram: block Reels, limit the endless feed and Explore, hide suggested accounts
> • Facebook: block Reels and limit the endless feed
> • TikTok: limit the endless feed, or block the whole site
> • X: block Explore and trends, hide suggested accounts
> • Threads, Reddit and LinkedIn: open the Following or Network feed first; hide promoted posts and recommendations on Reddit and LinkedIn
>
> STAY IN CONTROL
> Strict mode locks your choices for 24 hours, even after a browser restart. You can still add restrictions, but not remove them.
>
> PRIVATE BY DESIGN
> No account, analytics, ads or tracking. Settings stay in your browser. Filter rules are refreshed from a public file on GitHub; that request carries no browsing history or page content.
>
> FREE AND OPEN SOURCE
> Every feature is free. Source code: github.com/skar404/slowth (GPLv3).
>
> Also available for Safari on iPhone, iPad and Mac.

## Privacy policy

The manifest declares no data collection (`data_collection_permissions.required = ["none"]`).

> Slowth for Firefox does not collect, store or transmit personal data. Your settings are saved only in your browser's local extension storage. The only network request the add-on makes is a periodic download of public filter rules from gist.githubusercontent.com; it contains no browsing history, page content or identifiers.

## Notes for the reviewer

> Slowth hides short-video sections and endless feeds on 8 social sites, redirects their short-video URLs, or blocks a site with a bundled page (blocked.html).
>
> Permissions:
> - Host access to the 8 sites: content scripts hide elements with CSS; webNavigation redirects /shorts, /reels and similar URLs.
> - gist.githubusercontent.com: downloads public JSON filter rules (CSS selectors and URL patterns, no code) every 6 hours via alarms.
> - storage: settings. tabs: tell open tabs about setting changes and open the bundled pages.
>
> The UNSAFE_VAR_ASSIGNMENT (innerHTML) lint warning comes from content/{youtube,instagram,facebook,tiktok}.js. They assign a constant HTML template with no dynamic values, and all text is then set with textContent.
>
> No code is minified or generated. To test: open instagram.com/reels/ (redirected to the home page) or tiktok.com (blocked page); the toolbar button opens the settings popup.
