<div align="center">

<img src="docs/icon.png" width="120" alt="Slowth app icon" />

# Slowth — Short Video Blocker

**Infinite scroll is a bug. This is the patch.**

Slowth helps you use social media on your own terms. Hide Shorts, Reels and distracting recommendations, limit endless feeds, or block an entire supported website — without giving up the useful parts of the service.

Free and open source. No Slowth account, no mandatory subscription, no tracking analytics.

[![Download on the App Store](https://img.shields.io/badge/Download-App_Store-0D96F6?logo=apple&logoColor=white)](https://apps.apple.com/us/app/slowth-short-video-blocker/id6764140763)
[![Website](https://img.shields.io/badge/Website-slowth.app-6E56CF)](https://slowth.app/)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)

[Latest release](https://github.com/skar404/slowth/releases/latest) · [Privacy](#privacy) · [Get help](#feedback-and-support)

</div>

<p align="center">
  <img src="docs/showcase-00.jpg" width="30%" alt="Slowth on iPhone" />
  <img src="docs/showcase-01.jpg" width="30%" alt="App protection and temporary access" />
  <img src="docs/showcase-02.jpg" width="30%" alt="Safari blocking settings" />
</p>

*Screenshots illustrate an earlier interface; the current release includes an updated Web apps launcher and additional filters.*

## Get started

[Download Slowth from the App Store](https://apps.apple.com/us/app/slowth-short-video-blocker/id6764140763) for iPhone, iPad or Mac. On Mac, you can also install the signed and notarized `Slowth-macOS.zip` from [GitHub Releases](https://github.com/skar404/slowth/releases/latest): unzip it and move Slowth.app to Applications.

Choose the kind of protection that works for you:

| Mode | Availability | Screen recording needed? |
| --- | --- | --- |
| Safari extension | iOS/iPadOS 16+ and macOS 13+ | No |
| Built-in Web apps | iOS/iPadOS 18.4+ | No |
| Native app protection (real-time detection, beta) | iOS/iPadOS 16+ | Yes, for content recognition |

- **Safari:** enable Slowth in Safari's extension settings, grant website access for the services you want to filter, and choose your restrictions in Slowth.
- **Web apps:** open the Web apps section in Slowth and tap a service. Press and hold an icon to change its filters, hide it from the launcher or add a Home Screen shortcut.
- **Native apps:** grant Screen Time access, select the apps you want to protect, choose the content types, then start the screen broadcast using Apple's system prompt. This mode is optional.

You can use Safari and Web apps without enabling native app protection. If native protection is enabled as well, iOS may shield a website associated with a selected app; an app-only selection does not guarantee that its website remains accessible. On Mac, Slowth provides Safari blocking only, not screen monitoring or native app blocking.

## Supported websites and filters

Slowth supports the following eight services in Safari and in its built-in Web apps. Each service has its own set of switches; you can combine the filters or enable whole-site blocking instead.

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

The infinite-feed filter limits scrolling rather than removing every post. On Instagram it also covers Explore and Stories; Stories behavior includes reminders and is not a guarantee that every story disappears. On TikTok the feed limit stops scrolling after four screens on Home, For You, Following and Friends, while direct video links, search and profiles remain available. YouTube's infinite-feed limit targets Home; the separate Home-feed switch redirects Home to Subscriptions. Autoplay and suggested-video controls are independent.

Filters act on supported website surfaces and depend on their current layout. They are not a universal ad blocker, and sites can change in ways that require rule updates.

## Built-in Web apps (iPhone and iPad)

On iOS/iPadOS 18.4 or later, Slowth includes a focused WebKit-based browser for the eight supported services. It loads their websites with the same per-site blocking preferences as Safari, without using screen capture or requiring you to set Slowth as your default browser.

- Open a service from the icon grid, hide services you do not use, or adjust their filters from the icon's context menu.
- Add service-specific Home Screen shortcuts using the shortcut pages on [slowth.app](https://slowth.app/shortcuts/youtube/). These open the corresponding website inside Slowth, not the service's native app.
- Website sessions persist locally. There are seven separate WebKit profiles: Instagram and Facebook share a Meta profile; the other six services each have their own.
- Clear all embedded website data from settings to sign out of the sites and remove their cookies, cache and temporary downloads. Safari data, blocking preferences and files already saved to Files are not removed by this action.

The embedded browser verifies that its bundled extension can communicate with the app before opening a site. It attempts to restore protection if that connection is interrupted and reports a failure when protection cannot be verified.

**Browser limitations (beta):** this is a curated web-app launcher, not a full browser with arbitrary URL entry, a global history or a bookmark manager. External links and authentication popups may open in the originating profile. Some sign-in flows, including Google/YouTube passkey authentication, may fail. Browser-entitlement approval and successful passkey support are not established by this release. See [browser compatibility notes](docs/WEB_BROWSER_REQUEST.md).

## Native app protection (beta)

Website filters and native app detection are different features. Slowth cannot directly remove interface elements from third-party native iOS apps. Instead, it combines Apple's Screen Time controls with optional on-device screen recognition:

1. **Screen Time:** choose the apps you want to protect. Slowth uses Apple's Family Controls and Managed Settings to apply a system shield.
2. **ReplayKit:** start a screen broadcast yourself to allow real-time recognition. Apple's recording indicator remains visible.
3. **Core ML:** recognize supported short-video or story content locally. If a restricted content type is detected, Slowth can temporarily shield selected apps rather than hiding the individual video.

The current recognition model covers YouTube Shorts, Instagram Reels and Stories, Facebook Reels and Stories, and short-video surfaces on X. It does not recognize every type of content or every service supported in the web catalog.

The grouped app selection lets you choose up to 50 apps, configure shared short-video and Stories restrictions, and allow per-app content exceptions. Pauses apply to the group; a detection can shield multiple selected apps according to their settings. Selecting another app does not teach the model to recognize its content. Per-app content exceptions affect detection-triggered rests, not all forms of app protection.

Normally selected apps remain protected when the broadcast is stopped. Optional soft YouTube protection handles foreground usage differently to accommodate background playback. A temporary pause can also allow access. Stopping a broadcast is not a general unblock action.

Recognition is experimental: false detections, missed detections, and differences across devices and app versions are possible. The Release build uses Flat 15 (`flat-15-seed7-20261028`); the model metadata explicitly marks it as unqualified, with no independent holdout or physical-iPhone qualification. Automated tests are not a substitute for real-device validation. See the [blocking architecture](iOS/Blocking/README.md) and [model metadata](RealtimeShield/FlatDetector15Metadata.json) for details.

## Pauses and Strict mode

Temporary pauses on iPhone and iPad let you use protected services when necessary; restrictions resume when the pause ends. Native detection can also trigger progressively longer rests. Configure pause behavior in the app.

Strict mode locks enabled restrictions for 24 hours and persists across app restarts. Starting with version 2026.11.2, you can cancel a newly enabled Strict mode during its first minute. After that, you can strengthen supported restrictions but cannot weaken them; whole-site blocking cannot be newly enabled while the lock is active. A stricter native-app pause policy can also prevent pauses. Blocking-rule changes are deferred until the lock expires.

Strict mode is a voluntary commitment tool, not tamper-proof parental control or a guarantee of system-wide enforcement.

## Privacy

Slowth does not require its own account and has no analytics, tracking or advertising SDK, or developer-operated backend for collecting user data. Blocking preferences and enforcement run on-device. The app does not send your browsing history, page content, selected apps or screen frames to the developer.

**Safari:** the extension reads supported pages on your device to apply your selected filters. Preferences are stored locally and shared with the relevant Slowth extensions. Public blocking rules are periodically retrieved over HTTPS from GitHub Gist and cached on the device. These requests do not contain your browsing history, page content, screen frames or selected apps; GitHub receives ordinary connection information, such as your IP address. Strict mode defers applying rule changes.

**Web apps:** websites use their own network connections, cookies and sign-in systems. Slowth uses local, persistent profiles separate from Safari, denies website geolocation and motion/orientation permission requests, and applies a bundled list of rules that block selected third-party analytics and tracking requests. Camera and microphone access is subject to WebKit and system permission controls. Slowth may retain a limited same-service page URL locally to restore a session; it excludes URLs containing credentials, queries, fragments and sensitive authentication paths. This is not anonymous or incognito browsing, and the tracking rules do not stop all tracking by websites or their partners. Each destination's privacy policy still applies.

**Native app detection:** ReplayKit supplies screen frames only while the user-started broadcast is active. Frames are analyzed with Core ML on the device; audio is ignored. Neither Debug nor Release builds of this Slowth app save or upload those frames. Dataset capture, motion experiments and archive transfers are part of the separate Slowth Dev application, not this product. Apple represents app selections using privacy-protected tokens stored locally. No remote inference service is needed.

Slowth is not entirely network-free: websites, public rule downloads, and visits to slowth.app generate ordinary network requests. Website operators and infrastructure providers can receive connection information. If you contact support, the information you voluntarily send is used to respond.

Read the [privacy policy](https://slowth.app/privacy.html) and inspect the public source for the implementation. The privacy description here refers specifically to version 2026.11.5 of the main Slowth app.

## Release status

The latest stable GitHub app release as of **December 4, 2026** is **[2026.11.5 (build 41)](https://github.com/skar404/slowth/releases/tag/v2026.11.5)**, published on November 28, 2026. The US App Store listing also shows version 2026.11.5; store availability and rollout can vary by platform and region.

Highlights of 2026.11.5 ([PR #24](https://github.com/skar404/slowth/pull/24)):

- Expanded Safari and Web apps support to eight services, including Threads, Reddit and LinkedIn.
- Independent YouTube autoplay and suggested-video switches.
- A new Web apps grid, service shortcuts, alternate app icons and browser privacy improvements.
- Verified WebKit startup and better recovery from temporary native-messaging failures.

The release includes a universal, Developer ID-signed and notarized macOS ZIP for direct installation. The iOS IPA and Mac App Store package in GitHub Releases are the artifacts uploaded to TestFlight, published for verification; install store builds through TestFlight (when available to you) or the App Store. TestFlight processing and public App Store publication are separate steps.

Signed source tags, pinned model inputs, checksums and GitHub provenance attestations are available for release verification. They do not prove that an App Store download is byte-for-byte identical to the uploaded file, nor do they establish independent security or model-quality certification. See [build trust and provenance](docs/BUILD_TRUST.md).

## Feedback and support

Have a bug report, an idea for a new filter, or a service you would like to see supported? Open an [issue](https://github.com/skar404/slowth/issues), start a [discussion](https://github.com/skar404/slowth/discussions), or visit [Slowth Support](https://slowth.app/support.html).

For blocking issues, include your Slowth version, OS version, device model, affected service, and whether you were using Safari, a Web app or native app detection. Describe the expected and actual behavior; avoid sharing private messages, credentials or other sensitive information.

Slowth is maintained by Denis Malin as a free, open-source project. Donations are optional. The project plans to fund long-term maintenance through donations and grants, without requiring a subscription.

The published funding proposal requests USD 10,000 for six months of development after funding is received. This is a request, not an awarded grant. It covers usability, model improvement and evaluation, Apple-platform compatibility testing, independent build/release verification, outreach and an experimental Android feasibility prototype. No production Android release or full security audit is promised. See the [budget](BUDGET.md) and [funding manifest](funding.json). For funding and collaboration, contact [denis@malina.page](mailto:denis@malina.page).

## For developers

| Path | Purpose |
| --- | --- |
| `Shared/`, `App/`, `iOS/` | SwiftUI host apps, settings and platform integration |
| `WebExt/`, `Extension/`, `ExtensionIOS/` | Website filters, Safari extension and native messaging |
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

Further reading:

- [iOS blocking architecture](iOS/Blocking/README.md)
- [Safari and WebKit tests](WebExt/tests/README.md)
- [Build and release provenance](docs/BUILD_TRUST.md)
- [Model preparation and project boundaries](scripts/README.md#prepare-model-resources)

This repository contains the app targets, shared resources, build/release tooling and runtime tests. ML tooling, App Store operations and screenshot production are handled by the separate `slowth-dataset`, `slowth-app-store` and `slowth-marketing` projects. App builds use pinned, prepared model exports rather than requiring a training-dataset checkout.

## License

Slowth's source code is licensed under [GNU GPLv3](LICENSE). The distributed model resources identified in the [model license notice](RealtimeShield/MODEL_LICENSE.md) are also licensed under GPLv3. Private training data and captures are not published under that notice.

This project is tested with BrowserStack.
