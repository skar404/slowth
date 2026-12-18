# Slowth for Android (prototype)

**Block Reels & Shorts. Inside your apps.** The Android counterpart of Slowth for iPhone, iPad and Mac, with the same goal: take the endless feed out of social media and leave the rest. It lives in this repository but shares no code with the Apple apps or the browser ports; it is built, tested and released on its own.

When Reels, Shorts or Stories open, Slowth presses Back for you, and the tabs that lead into them stop responding to taps. Messages, search, profiles and subscriptions keep working.

| App | What is blocked |
| --- | --- |
| YouTube | Shorts |
| Instagram | Reels, Stories |
| Facebook | Reels, Stories (beta) |
| X | Swipeable video viewer |
| Snapchat | Spotlight; Stories tab |
| TikTok | Scrolling the feed (the app still opens), Stories |

Each app with more than one kind of content has its own switches (for example Instagram Reels and Instagram Stories). Tabs that lead straight into the feed (YouTube Shorts, Instagram Reels, Snapchat Spotlight and Stories) get an invisible cover that swallows taps. In TikTok the cover lies over the video feed itself (on the Friends tab, only above the tab bar): messages, search and the profile stay usable, but the feed cannot be swiped. TikTok Stories are closed with Back.

Also: pauses for 5/15/30 minutes, a 24-hour Strict mode (cancellable in its first minute, afterwards you can only strengthen), and local counters. English and Russian. No network access except the optional rules updates.

## Why it is simpler than on iOS

On iOS, Slowth cannot look inside another app. It records the screen with ReplayKit, recognizes Shorts with a Core ML model and shields the whole app through Screen Time. On Android, an **AccessibilityService** can read the UI tree of other apps (view ids, labels). So Slowth recognizes the screen from its elements and leaves it with a global Back action:

- no ML model, no screen recording, no frames;
- only the forbidden screen is closed, not the whole app;
- the service receives events **only from the watched packages** (`android:packageNames` in `res/xml/slowth_accessibility.xml`; TikTok has two package names), so Android sends it nothing from other apps.

The cost: rules depend on the apps' layout and break when an app renames its views. That is why the rules are data, not code, and can be updated.

## How it works

```
AccessibilityEvent (watched package only)
  → Policy.enabledFamilies(settings)       pause / Strict / per-app and per-family switches
  → Detector.detect(UI tree, rules.json)   pure function, unit tested on JSON fixtures
  → ActionThrottle.decide()                800 ms cooldown; 3rd Back within 3 s becomes Home
  → performGlobalAction(BACK | HOME) + toast + local counter
```

A debounced recheck 500 ms after the last event catches screens that settle without new events (returning to an open Shorts screen, Back that did nothing).

| Path | Purpose |
| --- | --- |
| `app/src/main/assets/rules.json` | Bundled detection rules |
| `detect/Detector.kt`, `Rules.kt`, `UiNode.kt` | Matching, no Android APIs |
| `detect/SlowthAccessibilityService.kt` | Events → detector → action |
| `detect/Inspector.kt`, `NodeJson.kt` | Debug dumps of UI trees |
| `policy/Policy.kt` | Pause and Strict rules, ported from `Shared/SharedStore.swift` |
| `rules/RulesRepository.kt` | Bundled rules + optional HTTPS update |
| `ui/SlowthScreen.kt` | Compose UI |

### Rules format

```json
{ "schema": 1, "version": 5, "apps": {
  "com.instagram.android": [
    { "family": "short_video", "viewId": "clips_viewer_view_pager", "minScreenFraction": 0.5 },
    { "family": "stories", "viewId": "reel_viewer_root", "minScreenFraction": 0.5 } ],
  "com.google.android.youtube": [
    { "family": "short_video", "descEquals": "Shorts", "action": "cover" } ] } }
```

All matchers of a rule must hold on one visible node: `viewId` (short or fully qualified), `descEquals`, `descContains`, `textEquals` (case-insensitive), `minScreenFraction` (filters small previews of Shorts inside an ordinary feed). Families: `short_video`, `stories`, `whole_app`. Actions: `back` (default), `home`, `cover`. `cover` does not leave the screen: it puts an invisible overlay over every matched element (such as the Reels or Shorts tab) that swallows taps, and removes it as soon as the app leaves the screen. A `cover` rule may name `aboveViewId`: the cover then stops at the top edge of that element, so it stays usable (TikTok's tab bar under the Friends feed). Unknown keys such as `note` are ignored, and so are rules with an action this build does not know, so newer rules files stay readable by older builds.

When auto-update is on, Slowth fetches `slowth_android_rules_v1.json` from the project's public Gist every 6 hours and keeps it only if it parses and its `version` is higher than the current one. Rule changes wait while Strict mode is active, as on iOS.

### Fixing a broken rule

1. In Slowth tap the version number seven times to turn on debug mode.
2. Tap **Arm inspector**, open the screen in the app within 15 seconds (blocking is suspended meanwhile).
3. Share the dump from the Inspector list. It contains the text on that screen, so review it first.
4. Find the stable id or label of the full-screen container, update `rules.json`, bump `version`, and add the dump (with personal text removed) to `app/src/test/resources/fixtures/` with a test in `DetectorTest`.

## Status of the rules

YouTube, Instagram, X and Snapchat rules were checked on a Pixel 7 Pro (Android 17) against the app versions named in each rule's `note`. Facebook rules are still **unverified** guesses marked `beta`. Known view ids, including ones reported by other open-source blockers, are collected in [docs/view-ids.md](docs/view-ids.md). The pipeline itself (event → detection → Back → toast → counter, pause, Strict, inspector) was checked end to end on an Android 15 emulator with a stand-in app. The emulator's preinstalled YouTube is too old to load Shorts.

## Build

Requirements: JDK 17+ and the Android SDK (platform 35). Run everything from `android/`:

```sh
cd android
bash scripts/verify-gradle-wrapper.sh                # wrapper jar and distribution match gradle.org
./gradlew testDebugUnitTest lintDebug assembleDebug   # app/build/outputs/apk/debug/
./gradlew assembleRelease                            # unsigned, R8-minified
```

CI runs the same commands in the `android` job of `.github/workflows/ci.yml`, only when files under `android/` change.

For a signed local release, create `keystore.properties` (gitignored) with `storeFile`, `storePassword`, `keyAlias`, `keyPassword`.

No third-party libraries, Google Play Services, Firebase or analytics. Only AndroidX, Compose and kotlinx-coroutines.

## Distribution

- **F-Droid (coming):** F-Droid builds and signs the app from source with its own key, so an install from GitHub Releases cannot be updated from F-Droid without reinstalling (until the recipe uses reproducible builds with our signature); the store texts are in `android/fastlane/metadata/android/`, and the recipe needs `subdir: android`. The build has no proprietary dependencies and no dependency-info blob. Remaining step: a merge request to `fdroiddata`.
- **Release tags:** pushing an `android-<versionName>` tag (for example `android-2026.12.1`) on `main` runs `.github/workflows/android-release.yml`. It checks the tag against `versionName` and the changelog, runs the tests, signs the APK with the release key from the `ANDROID_KEYSTORE_B64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and `ANDROID_KEY_PASSWORD` secrets and publishes it as a GitHub release (not marked latest). Run the workflow by hand with a `tag` input to publish an existing tag again. Plain `v*` tags remain the iOS/macOS release.
- **Google Play:** needs the Accessibility API declaration (non-accessibility-tool use, `isAccessibilityTool="false"`), a review video and Data safety "no data collected". The in-app disclosure dialog shown before opening the system settings is the required prominent disclosure. Google may still reject this use of the API, which is why F-Droid comes first.

**Installing an APK on Android 13+:** Android marks Accessibility as a restricted setting for apps installed outside a store, and the switch is greyed out. Open App info → ⋮ → *Allow restricted settings*, then turn Slowth on. The app explains this on its main screen.

Versions use calendar versioning (`2026.12.1`) with a counter of their own, independent of the app and browser versions; `versionCode` is an independent build counter and selects `fastlane/.../changelogs/<versionCode>.txt`.

## Limitations

- Recognition follows the apps' layout. An app update can break a rule until the rules are updated.
- Android lets anyone turn the service off in system settings, including during Strict mode. Strict mode is a commitment tool, not parental control.
- Some manufacturers (Xiaomi, Samsung, Huawei, Oppo) stop background services. The app links to battery settings.
- Only native apps are covered. Browsers are not watched in this version.

## License

GNU GPLv3, like the rest of the repository ([LICENSE](../LICENSE)).
