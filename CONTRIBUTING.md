# Contributing to Slowth

Thank you for helping. Slowth is maintained by one person, so clear reports and small, focused changes go a long way. You can write issues, discussions and pull requests in any language.

## Ways to help

| I want to… | Where to go |
| --- | --- |
| Report a wrong or missed block, a crash or a broken setting | [Open a bug report](https://github.com/skar404/slowth/issues/new/choose) |
| Ask for a new filter or service | [Use the request form](https://github.com/skar404/slowth/issues/new/choose) or start a [discussion](https://github.com/skar404/slowth/discussions) |
| Fix a website filter that broke | [Website filters](#website-filters-no-mac-needed), below |
| Improve the website or a translation | [Website and translations](#website-and-translations-no-mac-needed), below |
| Work on the app | [The app](#the-app-macos), below |
| Report a security or privacy problem | [SECURITY.md](SECURITY.md), privately |

GitHub issues are public. Hide personal information in screenshots, and do not post private messages, credentials or screen captures of other people's content. A written description is often enough.

## Reporting a detection problem

In-app recognition is experimental, so reports about it are especially useful. Please include:

- device model, iOS or iPadOS version, and Slowth version and build;
- the app and the kind of screen you were on (for example, "Instagram home feed, a video post");
- whether monitoring was active, and whether a pause, soft blocking or Strict mode was on;
- whether it happens every time or only sometimes.

## Website filters (no Mac needed)

The Safari extension and the built-in Web apps share plain JavaScript content scripts:

- `WebExt/content/` has one script per service plus shared feed filters;
- `WebExt/config.js` holds the service catalog and the bundled selector and redirect rules (`DEFAULT_RULES`);
- `WebExt/tests/` is a Node.js test suite with fixtures for each service.

Run the tests from the repository root with Node.js 22, the version CI uses:

```sh
node --test WebExt/tests/*.test.cjs tests/IOSPauses/*.test.cjs
node --test BrowserExtensions/tests/*.test.cjs
```

The Android app has its own Gradle build and tests; see [android/README.md](android/README.md).

When a site changes its layout, the usual fix is a selector or route for that service and a test that fails without it. The extension also downloads a public rules file that can supersede the bundled rules, and only the maintainer can update it, so note in the pull request when a rule should ship there too. [WebExt/tests/README.md](WebExt/tests/README.md) lists what the suite covers and the manual Safari checks that go with it. Say in the pull request what you verified in a real browser and what you did not.

## Website and translations (no Mac needed)

The site in `website/` is static and generated. Do not edit the generated HTML pages directly.

- English source strings are in `website/localization/source.json`.
- Translations are in `website/localization/messages/{locale}.json`.
- Page structure is in `website/localization/templates/`.

After a change, regenerate and check with Python 3.12 or newer:

```sh
python3 scripts/render_slowth.py
python3 scripts/render_slowth.py --check
python3 scripts/check_slowth.py --app-locales Localization/locales.json
python3 scripts/test_slowth_seo.py
```

Every message key must exist in every locale file; generation fails on missing or obsolete keys. Most translations were machine-assisted, so corrections from native speakers are welcome. See [website/README.md](website/README.md) for the details.

## The app (macOS)

You need macOS with Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen), Python 3 and Node.js. CI pins exact versions in `.github/workflows/ci.yml` and `scripts/release_tools/install_tools.sh`.

1. Copy `Configs/Local.xcconfig.example` to `Configs/Local.xcconfig` and fill in your team ID and bundle ID prefix.
2. Download the public model bundle named in the [README](README.md#for-developers). The private training data is not needed.
3. Validate an unsigned Release build:

   ```sh
   python3 scripts/release.py build \
     --model-bundle /absolute/path/to/Slowth-models.tar.gz \
     --output /tmp/slowth-public-build
   ```

Running on a device needs your own Apple signing and the Family Controls entitlement for your team. Simulator builds and automated tests do not exercise real Screen Time shields, ReplayKit or DeviceActivity delivery, so say in the pull request whether you tested on a device.

Run the checks that CI runs:

```sh
bash scripts/test_ios_blocking.sh
swift test --scratch-path build/runtime-tests
python3 -m unittest discover -s tests -p 'test_*.py'
python3 scripts/release.py check
```

Start with [iOS/Blocking/README.md](iOS/Blocking/README.md) before changing blocking behavior. Rules live in the policy module, not in UI setters or the detector's frame loop.

## Pull requests

- Keep each pull request to one topic and explain what changed and how you checked it.
- Add or update tests when you change behavior.
- **New files need an allowlist entry.** Release tooling only publishes paths listed in `PUBLIC_DIRS` and `PUBLIC_FILES` in `scripts/release_tools/core.py`. A new top-level file, or a new file under `docs/` or `.github/`, must be added there or `python3 scripts/release.py check` rejects it.
- Do not commit model weights, training data, device logs, signing material, or paths from your own machine. The release checks reject several of these.
- Leave version and build numbers alone. Releases are cut by the maintainer following the rules in [AGENTS.md](AGENTS.md).

## License

Slowth is licensed under [GNU GPLv3](LICENSE). By contributing, you agree that your contribution is licensed under the same terms.
