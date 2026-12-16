# Browser extensions

Ports of the Slowth Safari extension to other browsers. They are **builds, not
forks**: every filter, content script, popup page and translation comes from
[`../WebExt`](../WebExt), and each port adds only what its browser needs.

Nothing here is referenced by `project.yml`, so none of it can reach the
Safari, iOS or macOS app bundles (`tests/build.test.cjs` checks this). The
dependency goes one way only: ports read `WebExt`; `WebExt` knows nothing
about them and must not gain browser-specific code.

```
BrowserExtensions/
├── build.mjs                 node build.mjs <target> → dist/<target>/ + store zip
├── Standalone/
│   └── local-backend.js      native app stand-in for browsers without one
├── Chrome/target.json        how the Chrome package differs from WebExt
├── Firefox/                  target.json, host-access page, extra strings, AMO.md
└── tests/                    node --test tests/*.test.cjs
```

## How a port is built

`build.mjs <target>` reads `<Target>/target.json` and:

1. copies `WebExt` (without `tests/` and `manifest.json`);
2. copies locales the browser accepts (`locales.supported`, `locales.aliases`),
   applies `locales.replace` (e.g. "Safari" → "Chrome" in the store description,
   failing if the word survives) and merges `locales.messages` if given;
3. copies `files` (dist path → path relative to this folder);
4. derives `manifest.json` from `WebExt/manifest.json` — same sites and content
   scripts — sets the port's own `version`, removes `removePermissions`, rebuilds
   `background` (`service_worker` generated from WebExt's `background.scripts`,
   or `scripts`) with `background.inject` / `background.append`, and merges
   `manifest` overrides;
5. writes the same version into the popup footer, checks that every file the
   manifest names exists, and zips the package.

## Standalone backend

In Safari, settings, Strict mode and downloaded rules live in the host app and
the extension reaches them through `runtime.sendNativeMessage`
(`Extension/NativeExtensionMessageHandler.swift`, `Shared/SharedStore.swift`).
`Standalone/local-backend.js` is a JavaScript port of that contract on
`storage.local` (`slowthStore` key) and installs itself as
`runtime.sendNativeMessage` on `chrome` and `browser`, so the shared
`rules-loader.js` and `insights.js` run unchanged. It mirrors:

- per-site feature toggles with the shared defaults and legacy migration;
- Strict mode: 24 h, cancellable only in its first 60 s, repeated enabling
  renews nothing, only strengthening allowed while active, rules frozen;
- downloaded rules with ETag and attempt time;
- the feed reminder at most once per 7 calendar days.

Insights counters are dropped, and it never reports a web-app host, so
`background.js` does not try `connectNative`. When the native contract
changes, update this file and its tests in the same pull request.

## Chrome

```sh
cd BrowserExtensions
npm test
npm run build:chrome        # dist/chrome/ and dist/slowth-chrome-<version>.zip
```

Try it: `chrome://extensions` → Developer mode → **Load unpacked** →
`BrowserExtensions/dist/chrome`. Publish: upload the zip in the Chrome Web
Store developer dashboard. Listing:
<https://chromewebstore.google.com/detail/gkjfheckfpocohpejhaljilbdofagpnh> (item ID `gkjfheckfpocohpejhaljilbdofagpnh`).

Differences from Safari: settings live only in that Chrome profile (no sync
with the apps); Strict mode locks the popup, but the extension can still be
turned off in `chrome://extensions`; no Insights; locales Chrome does not
accept are dropped.

## Firefox

```sh
cd BrowserExtensions
npm test
npm run build:firefox       # dist/firefox/ and dist/slowth-firefox-<version>.zip
npx web-ext lint -s dist/firefox
```

Try it: `about:debugging` → This Firefox → **Load Temporary Add-on…** →
`BrowserExtensions/dist/firefox/manifest.json` (or `npx web-ext run -s dist/firefox`).
Publish: see [`Firefox/AMO.md`](Firefox/AMO.md).

What the Firefox target adds:

- an MV3 event page (`background.scripts`) with the shared scripts in WebExt's
  order, `local-backend.js` right after `config.js`;
- `browser_specific_settings.gecko`: add-on ID `slowth@malina.page` (permanent
  once published on AMO), Firefox 142+ (the first version, desktop and
  Android, that knows `data_collection_permissions`), and `none` declared as
  collected data;
- `permissions.js` + `permissions.html`: Firefox lets people withhold or revoke
  site access for MV3 add-ons, which silently disables every filter. The page
  opens after install or on startup while access is missing and asks for it
  with one button. Strings live in `Firefox/_locales` (en, ru; others fall back
  to en);
- all WebExt locales, with "Safari" → "Firefox" in the store description.

Firefox's `browser` namespace accepts the callbacks the shared code passes, so
`WebExt` needs no changes. Differences from Safari are the same as for Chrome:
settings stay in that Firefox profile, the add-on can be removed or disabled
while Strict mode is on, and there are no Insights.

## CI and releases

Chrome, Firefox and the iOS/macOS apps are built and released independently.

**CI** (`.github/workflows/ci.yml`): `scripts/ci_scope.py` picks the jobs a
change can affect. `BrowserExtensions/Chrome/` runs only the `chrome` job,
`BrowserExtensions/Firefox/` only `firefox` (with `web-ext lint`), the rest of
`BrowserExtensions/` both. `WebExt/` is shared, so it runs the apps job and
both browser jobs; app sources run only the apps job.

**Releases** are per browser, separate from the app's `v*` tags:

1. bump `version` in `<Target>/target.json` on `main` (`year.month.index`, its
   own counter: the first December 2026 release is `2026.12.1`, the next
   `2026.12.2`, the first January one `2027.1.1`);
2. push a tag `chrome-<version>` or `firefox-<version>` on that commit, for
   example `chrome-2026.12.1`;
3. `.github/workflows/browser-release.yml` checks the tag against
   `target.json` and `main`, runs the tests, builds (and lints Firefox), and
   creates a GitHub Release with the zip and its SHA-256 (never marked as the
   repository's latest release, which stays the app's);
4. upload the zip to the Chrome Web Store / AMO by hand.

A port ships whatever `WebExt` is on `main` at its tag, so a WebExt fix reaches
Chrome or Firefox users only with that port's next release.
