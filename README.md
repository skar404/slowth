<div align="center">

<img src="docs/icon.png" width="112" alt="Slowth app icon: a sloth hugging a no-entry sign" />

# Slowth

### Block Reels & Shorts. Inside your apps.

Slowth is a free, open-source short-video blocker for iPhone, iPad and Mac. It takes the endless feed out of social media and leaves the rest.
On iPhone and iPad it interrupts Instagram Reels, YouTube Shorts and Stories **inside the native apps**.
In Safari, Chrome and Firefox it removes Shorts and Reels from the page and caps bottomless feeds.

Everything runs on your device. No account, no subscription, no tracking.

[![Download on the App Store](https://img.shields.io/badge/Download-App_Store-0D96F6?logo=apple&logoColor=white)](https://apps.apple.com/app/id6764140763)
[![Available in the Chrome Web Store](https://img.shields.io/badge/Chrome-Web_Store-4285F4?logo=googlechrome&logoColor=white)](https://chromewebstore.google.com/detail/slowth/gkjfheckfpocohpejhaljilbdofagpnh)
[![Get the Firefox add-on](https://img.shields.io/badge/Firefox-Add--ons-FF7139?logo=firefoxbrowser&logoColor=white)](https://addons.mozilla.org/en-US/firefox/addon/slowth/)
[![Latest release](https://img.shields.io/github/v/release/skar404/slowth?label=Release&color=3f6b4b)](https://github.com/skar404/slowth/releases/latest)
[![Source checks](https://github.com/skar404/slowth/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/skar404/slowth/actions/workflows/ci.yml)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)

<a href="https://launchnest.io/p/slowth" rel="dofollow" title="slowth.app — Domain Rating by LaunchNest">
  <img src="https://launchnest.io/api/badge/dr?domain=slowth.app&style=tiny&shape=rect&color=dark" alt="slowth.app Domain Rating" width="240" />
</a>

[Website](https://slowth.app/) · [Setup guide](https://slowth.app/support.html) · [How it works](#how-in-app-blocking-works) · [Privacy](#privacy) · [Contribute](#contributing)

</div>

<p align="center">
  <img src="docs/screens.png" width="880" alt="Three Slowth screens on iPhone: the Apps tab with monitoring and the selected apps, the three-step setup for app protection, and the Safari tab with per-site switches" />
</p>

<p align="center"><em>Captured from the November 2026 build. Later releases add a Web apps launcher and more site filters.</em></p>

> **Infinite scroll is a bug. This is the patch.**

You open Instagram to answer a message and look up forty minutes later. Deleting the app is no fix when your friends are in it. Slowth steps between you and the part that was built to keep you there.

If Slowth gives you an evening back, a ⭐ on this repository helps other people find it.

## Why Slowth

- **It works inside native apps.** iOS gives developers no way to hide a tab in someone else's app, so most blockers work only in Safari or in a browser of their own. Slowth recognizes Reels, Shorts and Stories on the screen with a small on-device Core ML model and asks Screen Time to shield the app for a short rest. No jailbreak, VPN or configuration profile.
- **Three ways to block.** Native apps on iPhone and iPad, a browser extension for Safari, Chrome and Firefox, and built-in web apps that open each service with the same filters and no screen recording.
- **Private by construction.** No Slowth account, analytics, advertising SDK or developer backend. Screen frames are analyzed in memory on the device and are neither saved nor uploaded.
- **Free and open.** GPLv3, no subscription, no paywall. The App Store build offers optional one-time tips; they unlock nothing.
- **No third-party libraries.** Apple frameworks, SwiftUI and plain JavaScript; no SDKs or package dependencies to audit.
- **Releases you can check.** Signed source tags, pinned model inputs, checksums and GitHub provenance attestations. See [build trust and provenance](docs/BUILD_TRUST.md).
- **Honest about its limits.** Recognition is experimental and can miss content or block an ordinary screen. The [limitations](#limitations) are part of the documentation, not the fine print.

## How in-app blocking works

<p align="center">
  <img src="docs/how-it-works.svg" width="880" alt="Pipeline: you start a screen broadcast with ReplayKit; each frame is downscaled to 192 by 384 pixels in memory; a Core ML classifier labels it four times a second; a detection must hold in 3 of the last 5 frames; Screen Time then shields the selected apps for a short rest. Nothing leaves the device." />
</p>

Slowth cannot remove a tab or a single video from a third-party app. It combines three Apple frameworks instead:

1. **Screen Time.** You choose the apps to protect. Slowth uses Family Controls and Managed Settings to put a system shield over them.
2. **ReplayKit.** You start a screen broadcast yourself, from Apple's system prompt. The recording indicator stays visible for as long as it runs.
3. **Core ML.** A compact classifier (11 classes, 192 × 384 input) labels the screen four times a second: YouTube Shorts, Instagram or Facebook Reels and Stories, short videos on X, or an ordinary screen. A detection has to hold in 3 of the last 5 frames before anything happens.

When a restricted screen is recognized, Slowth shields the selected apps for a short rest instead of hiding the individual video. Ordinary screens stay available between detections. With monitoring off, selected apps stay shielded unless a pause or soft blocking allows them, so stopping the broadcast is not an unblock button.

The published model bundle is under 1 MB. The model runs in the broadcast extension; the host app ships no copy of it. Enforcement is fail-closed: if the classifier or storage fails, the policy keeps protection on rather than clearing it.

Deeper reading: [blocking architecture and policy](iOS/Blocking/README.md) · [model history and evaluation](docs/FLAT_MODEL.md) · [model metadata](RealtimeShield/FlatDetector18Metadata.json)

## What it blocks

### In native apps (iPhone and iPad, beta)

The current recognition model covers YouTube Shorts, Instagram Reels and Stories, Facebook Reels and Stories, and short-video surfaces on X. It does not recognize every type of content or every service in the web catalog.

Any other app in Apple's Screen Time picker, such as TikTok, Snapchat or a game, can be selected for whole-app blocking. Selecting an app does not teach the model to recognize its content.

### On Android (prototype, coming to F-Droid)

The Android app in [`android/`](android/README.md) reads the layout of six apps through an Accessibility service and leaves the feed for you, with no screen recording and no model. Each app has its own switches.

| App | What it does |
| --- | --- |
| YouTube | Leaves Shorts; the Shorts tab ignores taps |
| Instagram | Leaves Reels and Stories; the Reels tab ignores taps |
| Facebook | Leaves Reels and Stories (beta) |
| X | Leaves the swipeable video viewer |
| Snapchat | Leaves Spotlight; the Spotlight and Stories tabs ignore taps |
| TikTok | The app opens, but the feed can't be scrolled; Stories close |

Pauses and Strict mode work as on iPhone. The app has no network access except optional rules updates, and it is GPL-3.0 like the rest of the repository. A signed APK is on [GitHub Releases](https://github.com/skar404/slowth/releases?q=android-&expanded=true) under `android-*` tags; F-Droid is coming.

### In Safari, Chrome, Firefox and the built-in Web apps

Eight services, each with its own switches. Combine the filters or block the whole site.

| Service | Available content and feed filters |
| --- | --- |
| YouTube | Block Shorts; hide Home feed (open Subscriptions instead); limit infinite feed; disable next-video autoplay; hide suggested videos |
| Instagram | Block Reels; limit infinite feed; Stories control; open Following; hide suggested accounts |
| TikTok | Limit infinite feed; open Following; hide purchase and install offers |
| Facebook | Block Reels; limit infinite feed; open Feeds |
| X (Twitter) | Block Explore & trends; open Following; hide suggested accounts |
| Threads | Open Following |
| Reddit | Open Following; hide promoted posts; hide recommendations; use old Reddit |
| LinkedIn | Open Network feed; hide promoted posts and recommendations; hide news sidebar |

**Whole-site blocking is available for all eight services** and overrides the other filters for that site. This is a fixed service catalog, not a general-purpose website blacklist.

<details>
<summary>How the feed filters behave</summary>

The infinite-feed filter limits scrolling rather than removing every post. On Instagram it also covers Explore and Stories; Stories behavior includes reminders and is not a guarantee that every story disappears. On TikTok the feed limit stops scrolling after four screens on Home, For You, Following and Friends, while direct video links, search and profiles remain available. YouTube's infinite-feed limit targets Home; the separate Home-feed switch redirects Home to Subscriptions. Autoplay and suggested-video controls are independent.

Filters act on supported website surfaces and depend on their current layout. They are not a universal ad blocker, and sites can change in ways that require rule updates.

</details>

## Get started

[Download Slowth from the App Store](https://apps.apple.com/app/id6764140763) for iPhone, iPad or Mac. On Mac, you can also install the signed and notarized `Slowth-macOS.zip` from [GitHub Releases](https://github.com/skar404/slowth/releases/latest): unzip it and move Slowth.app to Applications.

For other browsers, install the extension from the [Chrome Web Store](https://chromewebstore.google.com/detail/slowth/gkjfheckfpocohpejhaljilbdofagpnh) or [Firefox Add-ons](https://addons.mozilla.org/en-US/firefox/addon/slowth/). It works on its own, without the Slowth app.

Choose the kind of protection that works for you:

| Mode | Availability | Screen recording needed? |
| --- | --- | --- |
| Safari extension | iOS/iPadOS 16+ and macOS 13+ | No |
| Chrome extension | Chrome 111+ | No |
| Firefox add-on | Firefox 142+ | No |
| Built-in Web apps | iOS/iPadOS 18.4+ | No |
| Native app protection (real-time detection, beta) | iOS/iPadOS 16+ | Yes, for content recognition |

- **Safari:** enable Slowth in Safari's extension settings, grant website access for the services you want to filter, and choose your restrictions in Slowth.
- **Chrome and Firefox:** install the extension, allow access to the supported sites if the browser asks, and choose your restrictions from the toolbar button. Settings stay in that browser profile and do not sync with the apps.
- **Web apps:** open the Web apps section in Slowth and tap a service. Press and hold an icon to change its filters, hide it from the launcher or add a Home Screen shortcut.
- **Native apps:** grant Screen Time access, select the apps you want to protect, choose the content types, then start the screen broadcast using Apple's system prompt. This mode is optional.

You can use Safari and Web apps without enabling native app protection. If native protection is enabled as well, iOS may shield a website associated with a selected app; an app-only selection does not guarantee that its website remains accessible. The Mac app provides Safari blocking only, not screen monitoring or native app blocking.

The [step-by-step setup guide](https://slowth.app/support.html) covers permissions, pauses and troubleshooting.

## Built-in Web apps (iPhone and iPad)

On iOS/iPadOS 18.4 or later, Slowth includes a focused WebKit-based browser for the eight supported services. It loads their websites with the same per-site blocking preferences as Safari, without using screen capture or requiring you to set Slowth as your default browser.

- Open a service from the icon grid, hide services you do not use, or adjust their filters from the icon's context menu.
- Add service-specific Home Screen shortcuts using the shortcut pages on [slowth.app](https://slowth.app/shortcuts/youtube/). These open the corresponding website inside Slowth, not the service's native app.
- Website sessions persist locally. There are seven separate WebKit profiles: Instagram and Facebook share a Meta profile; the other six services each have their own.
- Clear all embedded website data from settings to sign out of the sites and remove their cookies, cache and temporary downloads. Safari data, blocking preferences and files already saved to Files are not removed by this action.

The embedded browser verifies that its bundled extension can communicate with the app before opening a site. It attempts to restore protection if that connection is interrupted and reports a failure when protection cannot be verified.

**Browser limitations (beta):** this is a curated web-app launcher, not a full browser with arbitrary URL entry, a global history or a bookmark manager. External links and authentication popups may open in the originating profile. Some sign-in flows, including Google/YouTube passkey authentication, may fail. Browser-entitlement approval and successful passkey support are not established by this release. See [browser compatibility notes](docs/WEB_BROWSER_REQUEST.md).

## Pauses and Strict mode

Temporary pauses on iPhone and iPad let you use protected services when necessary; restrictions resume when the pause ends. Native detection can also trigger progressively longer rests. Configure pause behavior in the app.

Strict mode locks enabled restrictions for 24 hours and persists across app restarts. Starting with version 2026.11.2, you can cancel a newly enabled Strict mode during its first minute. After that, you can strengthen supported restrictions but cannot weaken them; whole-site blocking cannot be newly enabled while the lock is active. A stricter native-app pause policy can also prevent pauses. Blocking-rule changes are deferred until the lock expires.

In Chrome and Firefox, Strict mode locks the extension's settings, but the extension itself can still be turned off or removed in the browser.

Strict mode is a voluntary commitment tool, not tamper-proof parental control or a guarantee of system-wide enforcement.

## Limitations

- **Recognition is experimental.** False detections, missed detections, and differences across devices and app versions are possible. The Release build uses Flat 18 (`flat-18-seed7-20261219`); the model metadata explicitly marks it as unqualified, with no independent holdout or physical-iPhone qualification. Automated tests are not a substitute for real-device validation.
- **The shield covers the whole app.** Website filters and native app detection are different features. Slowth cannot directly remove interface elements from third-party native iOS apps; a detection can shield multiple selected apps according to their settings.
- **The broadcast sees the whole screen.** While monitoring runs, ReplayKit supplies images of whatever is on screen, which can include other apps and sensitive information. Choosing apps limits what is blocked, not what the broadcast contains. See [Privacy](#privacy).
- **iOS can stop a broadcast.** Slowth cannot silently restart one for you; return to the app and start monitoring again.
- **Web filters follow site layouts.** Sites can change in ways that require rule updates.
- **The Mac app is Safari only.** Screen monitoring and native app blocking are iPhone and iPad features.
- **Android is an unreleased prototype.** The rules follow the apps' layout and were checked on one phone; an app update can break them until the rules are updated. Android lets anyone turn the Accessibility service off, even during Strict mode.

<details>
<summary>Native app protection in detail</summary>

The grouped app selection takes whole Screen Time categories (each blocks every app in it, including ones installed later) and up to 50 single apps, and lets you configure shared short-video and Stories restrictions, and allow per-app content exceptions. Pauses apply to the group; a detection can shield multiple selected apps according to their settings. Selecting another app does not teach the model to recognize its content. Per-app content exceptions affect detection-triggered rests, not all forms of app protection.

Normally selected apps remain protected when the broadcast is stopped. Optional soft YouTube protection handles foreground usage differently to accommodate background playback. A temporary pause can also allow access. Stopping a broadcast is not a general unblock action.

</details>

## Privacy

Slowth does not require its own account and has no analytics, tracking or advertising SDK, or developer-operated backend for collecting user data. Blocking preferences and enforcement run on-device. The app does not send your browsing history, page content, selected apps or screen frames to the developer.

**Safari:** the extension reads supported pages on your device to apply your selected filters. Preferences are stored locally and shared with the relevant Slowth extensions. Public blocking rules are periodically retrieved over HTTPS from GitHub Gist and cached on the device. These requests do not contain your browsing history, page content, screen frames or selected apps; GitHub receives ordinary connection information, such as your IP address. Strict mode defers applying rule changes.

**Chrome and Firefox:** the extension applies the same filters on your device and keeps its settings in the browser's local extension storage. It downloads the same public rules from GitHub Gist, with no browsing history or page content in the request.

**Web apps:** websites use their own network connections, cookies and sign-in systems. Slowth uses local, persistent profiles separate from Safari, denies website geolocation and motion/orientation permission requests, and applies a bundled list of rules that block selected third-party analytics and tracking requests. Camera and microphone access is subject to WebKit and system permission controls. Slowth may retain a limited same-service page URL locally to restore a session; it excludes URLs containing credentials, queries, fragments and sensitive authentication paths. This is not anonymous or incognito browsing, and the tracking rules do not stop all tracking by websites or their partners. Each destination's privacy policy still applies.

**Native app detection:** ReplayKit supplies screen frames only while the user-started broadcast is active. Frames are analyzed with Core ML on the device; audio is ignored. Neither Debug nor Release builds of this Slowth app save or upload those frames. Dataset capture, motion experiments and archive transfers are part of the separate Slowth Dev application, not this product. Apple represents app selections using privacy-protected tokens stored locally. No remote inference service is needed.

Slowth is not entirely network-free: websites, public rule downloads, and visits to slowth.app generate ordinary network requests. Website operators and infrastructure providers can receive connection information. If you contact support, the information you voluntarily send is used to respond.

Read the [privacy policy](https://slowth.app/privacy.html) and inspect the public source for the implementation. The privacy description here refers specifically to version 2026.11.5 of the main Slowth app.

<a name="feedback-and-support"></a>

## Contributing

Bug reports, filter fixes and ideas are welcome, in any language. Start with [CONTRIBUTING.md](CONTRIBUTING.md).

- **Something is blocked that should not be, or the other way round?** Open an [issue](https://github.com/skar404/slowth/issues/new/choose). Include your Slowth version, OS version, device model, affected service, and whether you were using Safari, Chrome, Firefox, a Web app or native app detection. Describe the expected and actual behavior; avoid sharing private messages, credentials or other sensitive information.
- **A website changed and a filter broke?** The website filters are plain JavaScript in [`WebExt/content/`](WebExt/content) with a Node test suite. You can fix and test them without a Mac.
- **An idea, or a service you would like supported?** Start a [discussion](https://github.com/skar404/slowth/discussions) or use the request form.
- **Found a security or privacy problem?** Please report it privately; see [SECURITY.md](SECURITY.md).

You can also visit [Slowth Support](https://slowth.app/support.html) or write to [denis@malina.page](mailto:denis@malina.page).

## For developers

| Path | Purpose |
| --- | --- |
| `Shared/`, `App/`, `iOS/` | SwiftUI host apps, settings and platform integration |
| `WebExt/`, `Extension/`, `ExtensionIOS/` | Website filters, Safari extension and native messaging |
| `BrowserExtensions/` | Chrome and Firefox builds of the same extension, kept out of the Xcode project ([details](BrowserExtensions/README.md)) |
| `android/` | Android prototype: an Accessibility service that leaves Shorts, Reels and Stories; shares no code with the Apple apps ([details](android/README.md)) |
| `iOS/WebApps/` | Embedded WebKit browser, profiles, permissions and lifecycle |
| `RealtimeShield/` | ReplayKit processing and on-device Core ML recognition |
| `iOS/Blocking/` and iOS helper extensions | Screen Time enforcement, pauses and shields |
| `scripts/`, `project.yml` | Build and release tooling; XcodeGen project definition |

Build on macOS using Xcode, XcodeGen, Python 3 and Node.js. See [build requirements and release verification](docs/BUILD_TRUST.md) for the toolchain, signing requirements and public build process. Device distribution requires the appropriate Apple signing and Family Controls entitlements.

A clean public checkout needs the pinned public model bundle, but not the private training dataset. Download `Slowth-models.tar.gz` from [v2026.11.5](https://github.com/skar404/slowth/releases/tag/v2026.11.5) or the corresponding [model release](https://github.com/skar404/slowth/releases/tag/models-flat-15-seed7-20261028). From the repository root, validate a local unsigned Release build with:

```sh
python3 scripts/release.py build \
  --model-bundle /absolute/path/to/Slowth-models.tar.gz \
  --output /tmp/slowth-public-build
```

Choose a fresh output directory. This command builds and validates local Release archives; it does not publish or upload an app. Debug builds may reference private experimental resources.

Insights (`iOS/Insights/`, `InsightsReportIOS/`) is unfinished: it sits behind `FeatureFlags.insightsEnabled`, which is off in production, and its Screen Time report extension is embedded only in Debug builds. Release apps don't ship it.

Further reading:

- [iOS blocking architecture](iOS/Blocking/README.md)
- [Safari and WebKit tests](WebExt/tests/README.md)
- [Build and release provenance](docs/BUILD_TRUST.md)
- [Model preparation and project boundaries](scripts/README.md#prepare-model-resources)

This repository contains the app targets, shared resources, build/release tooling and runtime tests. ML tooling, App Store operations and screenshot production are handled by the separate `slowth-dataset`, `slowth-app-store` and `slowth-marketing` projects. App builds use pinned, prepared model exports rather than requiring a training-dataset checkout.

## Releases and verification

Stable versions are published on [GitHub Releases](https://github.com/skar404/slowth/releases) and in the [App Store](https://apps.apple.com/app/id6764140763). The [Chrome](https://chromewebstore.google.com/detail/slowth/gkjfheckfpocohpejhaljilbdofagpnh) and [Firefox](https://addons.mozilla.org/en-US/firefox/addon/slowth/) extensions are released separately, with their own version numbers. Store availability and rollout can vary by platform and region, and TestFlight processing and public App Store publication are separate steps, so the two can briefly show different versions.

App releases on GitHub normally include a universal, Developer ID-signed and notarized macOS ZIP for direct installation. The iOS IPA and Mac App Store package in GitHub Releases are the artifacts uploaded to TestFlight, published for verification; install store builds through TestFlight (when available to you) or the App Store.

Signed source tags, pinned model inputs, checksums and GitHub provenance attestations are available for release verification. They do not prove that an App Store download is byte-for-byte identical to the uploaded file, nor do they establish independent security or model-quality certification. See [build trust and provenance](docs/BUILD_TRUST.md).

## Support the project

Slowth is maintained by Denis Malin as a free, open-source project. One independent developer; no venture capital, growth team or A/B testing department. Donations are optional. The project plans to fund long-term maintenance through donations and grants, without requiring a subscription.

The published funding proposal requests USD 10,000 for six months of development after funding is received. This is a request, not an awarded grant. It covers usability, model improvement and evaluation, Apple-platform compatibility testing, independent build/release verification, outreach and an experimental Android feasibility prototype. No production Android release or full security audit is promised. See the [budget](BUDGET.md) and [funding manifest](funding.json). For funding and collaboration, contact [denis@malina.page](mailto:denis@malina.page).

The cheapest way to help is free: ⭐ the repository, tell someone who keeps losing evenings to Reels, or [report what broke](https://github.com/skar404/slowth/issues/new/choose).

## License

Slowth's source code is licensed under [GNU GPLv3](LICENSE). The distributed model resources identified in the [model license notice](RealtimeShield/MODEL_LICENSE.md) are also licensed under GPLv3. Private training data and captures are not published under that notice.

This project is tested with BrowserStack.
