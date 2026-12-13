# Release versioning

- Use `year.month.index` for marketing versions (for example, `2026.8.1`); omit leading zeros so the version is valid in the WebExtension manifest too.

- When changing the app's marketing version, also increment the build number. Use one monotonically increasing build counter across all versions and both iOS and macOS; never reset it for a new version.
- Increment the build number for each new build intended for upload to App Store Connect, including replacement builds of the same marketing version. Ordinary local builds do not need an increment.
- Keep `CURRENT_PROJECT_VERSION` identical for the host apps and every extension. Update the base setting and all target overrides in `project.yml`; choose a number greater than every current value and any higher uploaded value known in the conversation.
- Keep `MARKETING_VERSION`, `WebExt/manifest.json`'s `version`, and the version label in `WebExt/app.html` synchronized.
- Browser ports in `BrowserExtensions/` are released independently of the apps and of each other: each has its own `version` in `BrowserExtensions/<Target>/target.json` (same `year.month.index` format, its own counter) and is released by a `chrome-<version>` / `firefox-<version>` tag (for example `chrome-2026.12.1`) on `main`. App releases never change those versions, and a port release never changes the app's.
- The Android app in `android/` is released independently too: `versionName` in `android/app/build.gradle.kts` uses the same `year.month.index` format with its own counter, `versionCode` is its own build counter, and it is released by an `android-<version>` tag (for example `android-2026.12.1`) on `main` with `android/fastlane/metadata/android/en-US/changelogs/<versionCode>.txt` present. It shares no code with the apps; app and port releases never change its version.
- Regenerate the Xcode project with `xcodegen generate` and verify the resulting version/build settings.
