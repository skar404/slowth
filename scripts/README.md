# App utilities

GitHub Actions checks, build attestations and the optional TestFlight upload are
documented in [Build provenance and TestFlight](../docs/BUILD_TRUST.md).

Run these macOS utilities from the **repository root**. The neighboring projects
are `slowth-dataset` (ML/data), `slowth-app-store` (store operations), and
`slowth-marketing` (screenshot studio). Each owns its dependencies and tests.
No `data-model` symlink is needed.

## App Store listing metadata

`APP_STORE_METADATA.json` holds the app name, subtitle, keywords and promotional
text for all 50 App Store localizations; `APP_STORE_LOCALIZATION.md` explains the
rules. These two scripts need only Python 3 and run on any platform:

```sh
python3 scripts/check_app_store_metadata.py                      # limits, duplicates, locale set
python3 scripts/check_app_store_metadata.py --export build/store-metadata
python3 scripts/app_store_search_rank.py --csv build/search-rank.csv
```

The first validates the file and can export it in the fastlane `metadata`
layout for the store-operations project. The second queries the public iTunes
Search API and prints where Slowth appears for a fixed list of searches; see
[App Store search visibility](../docs/APP_STORE_SEARCH.md).

## Research-code boundary

Recording/export tools and their HTTP receiver now belong to `slowth-dev`.
Run `python3 scripts/verify_no_research_code.py --app /path/to/Unscroll.app`
to reject their symbols in all host/extension executables and Debug dylibs.
The same check is included in `verify_app_configuration.py` for both configurations.

## Prepare model resources

Local Xcode builds read app-owned, ignored `Models/exports`, never dataset paths.
The checked-in `scripts/model-assets.json` pins the resource inventory and hashes.

```sh
# Published Release bundle; no dataset checkout needed:
python3 scripts/prepare_models.py --model-bundle /path/to/models.tar.gz
# Full Debug set from explicit local frozen exports:
python3 scripts/prepare_models.py --configuration Debug --exports-root ../slowth-dataset/exports
# Save a private Debug archive for another independent app checkout:
python3 scripts/prepare_models.py --configuration Debug --check --output-bundle /path/to/new-debug-models.tar.gz
# Import that archive with --configuration Debug --model-bundle PATH.
xcodegen generate
```

Release uses Flat 15; Debug keeps all existing historical candidates. Preparation
checks every required file before installing it. Release archives retain their
published `data-model/exports/` member names; import maps them to `Models/exports`.
Debug archives contain private experimental metadata and must not be published.
Weights, training data and credentials are not source files and stay out of Git.
To explicitly verify compact metadata derivation from frozen exports, run
`python3 scripts/prepare_release_resources.py --check --exports-root ../slowth-dataset/exports`.
Normal release checks only need app-owned runtime metadata.

## Generate icons

```sh
swift scripts/make-icons.swift build/generated-icons
```

Requires macOS/AppKit and Swift. The optional first argument is the output
folder (default: current directory); the script creates it and writes
`icon-<size>.png` for 16, 32, 48, 64, 96, 128, 256, 512 and 1024 pixels.
Existing same-named files may be overwritten. It does not update asset catalogs
or the Xcode project; inspect generated images before copying them into the app.

## Collect Realtime Shield device logs

Connect and trust the iPhone, reproduce the issue, then run:

```sh
scripts/collect_realtime_shield_logs.sh 30m
# Optional device UDID and output root:
scripts/collect_realtime_shield_logs.sh 2h DEVICE_UDID logs/realtime-shield
```

Arguments: `[duration] [device-udid] [output-root]`. Duration is a positive integer
followed by `m`, `h` or `d` (default `30m`). With multiple devices, pass the UDID.
The default output root is `logs/realtime-shield`, relative to the current
working directory; each collection creates a UTC-timestamped subdirectory.
macOS may prompt for administrator authorization through `sudo` to collect logs
from a physical device.

Outputs: `realtime-shield.logarchive`, `events.ndjson`, `errors.ndjson`,
`errors.log`, `metrics.ndjson`, `metrics.log`, and `summary.txt`, filtered to
`com.slowth.realtimeshield`. Open the archive in Console.app. Treat device logs
as private diagnostics, not training labels or model qualification evidence.

Production resources remain in root `RealtimeShield/`. Run `xcodegen generate`
from the application repository root.

## Release resources

`python3 scripts/prepare_release_resources.py` derives the compact Cascade V10
metadata and `iOS/Info-Release.plist`. It verifies the frozen export hash, drops
the training-frame calibration inventory and local checkpoint paths, and removes Debug Photos permissions.
Use `--check` to verify the generated files without writing. When selecting a new
model, update the pinned source and runtime metadata identities together.

`python3 scripts/verify_app_configuration.py --configuration Release --app PATH`
checks a built iOS app and Broadcast extension for the intended models, exact
metadata/weights and Photos permissions. Use `--configuration Debug` for the full
test resource set.

## Releases

Use **one entry point**: `python3 scripts/release.py`.

```sh
python3 scripts/release.py check

# Validate both platforms without signing or uploading.
python3 scripts/release.py ci --model-release models-v10-1

# Build both apps: notarized Mac ZIP + iOS IPA and macOS PKG uploaded to TestFlight.
# Increment every build number, regenerate, sign the commit and push main first.
python3 scripts/release.py ci --model-release models-v10-1 --testflight

# Publish a NEW app version: update marketing version + shared build number first,
# regenerate, sign the source commit and push main, then:
python3 scripts/release.py tag --gpg-key YOUR_GPG_FINGERPRINT
# Release candidate: same numeric app version, fresh build number, GitHub prerelease.
python3 scripts/release.py tag --rc 1 --gpg-key YOUR_GPG_FINGERPRINT
# Or push an annotated tag signed with that key: git tag -s ...; git push origin ...
# CI builds both platforms, uploads to TestFlight and publishes the verified assets.

# Local unsigned builds (both by default; --platform iOS or macOS selects one).
python3 scripts/release.py build --model-bundle /path/to/Slowth-models.tar.gz \
  --output /tmp/slowth-validation
```

A push of a **new signed `v<MARKETING_VERSION>` tag** starts automatic publication.
The tag must point to the current signed main commit and match the app version.
`release-tag.yml` verifies it and dispatches `release-ci.yml` on main. The protected
workflow rechecks the same commit/tag before accessing Apple credentials, builds
both apps, waits for both TestFlight uploads to process, verifies provenance and
publishes a GitHub Release only after downloading and checking its draft assets.
If main moves before dispatch, the run stops; it never substitutes another commit.

Ordinary main pushes and `ci` commands do not create releases. Do not run
`ci --testflight` first for a version you intend to release by tag: the tag run
builds and uploads, so it needs a fresh build number. Existing tags/releases are
never overwritten. The former `version --publish` flow is disabled to prevent
creating a tag that uploads the same build twice; `version` without `--publish`
remains a legacy local evidence-inspection command.

Automatic releases contain eleven assets: the exact `Unscroll.ipa` and
`Slowth-macOS-TestFlight.pkg` sent to Apple, the notarized universal
`Slowth-macOS.zip`, `Slowth-models.tar.gz`, `build-manifest.json`, four build
attestation bundles, `SHA256SUMS`, and `checksums-attestation.jsonl`.
The tag/commit use your local GPG key. CI uses GitHub keyless attestations for
artifacts/checksums; it never receives your private GPG key. Older releases and
model releases keep their existing `SHA256SUMS.asc` signatures.

The IPA and TestFlight PKG are for verification; install through TestFlight/App Store.
Extract the Mac ZIP and move Slowth.app to Applications for direct installation.
Automatic model input is pinned by release name and archive SHA-256 in
`scripts/release_tools/automatic.py`; individual model pins are checked too.
Update those reviewed pins together when switching models.

Models stay out of Git. Reuse `--model-release v2026.8.2` after publishing that
version, or an existing `models-*` release while bootstrapping. When the pinned
models change, `models --tag models-NEW --gpg-key KEY --publish` remains an explicit
input-publication utility; it never runs automatically. `models --tag TAG` only
prepares local assets, and `--model-bundle FILE` imports an existing model package.

Private exports, datasets, checkpoints, credentials, debug symbols, raw logs and
Xcode archives are not release assets. Shared implementation lives in
`scripts/release_tools/`; these are not separate entry points. Native UI diagnostics
remain separate utilities.

See [Build provenance and TestFlight](../docs/BUILD_TRUST.md) for setup, recovery,
Apple secrets, and evidence verification.

## Native localization

Run `python3 scripts/verify_localization_catalogs.py` before a build. The 64 locale
identifiers in `Localization/locales.json` are required for every translatable
entry in `Localizable`, `WebApps`, `Interface`, `ApplicationNavigation`,
`PauseActivity`, `ShieldNotifications` and `HomeWidgets`. Explicit `shouldTranslate: false` entries are exempt.
The gate checks nonempty translated values, positional format arguments, and
plural branches (including the mandatory `other` fallback).

After building, run `python3 scripts/verify_localization_bundles.py PATH_TO_APP`.
It checks `Localizable` and `WebApps` in the host and every extension, plus the
iOS-specific tables in their host and extension consumers. Both `.strings` and `.stringsdict` values are compared
with the source catalogs. Release builds run both gates automatically.

Regression tests: `python3 -m unittest discover -s tests -p 'test_localization_catalogs.py'`.
For scope, translation provenance and device QA, see
[the iOS localization notes](../docs/IOS_LOCALIZATION.md).

## Local refactoring checks

Run `node --test WebExt/tests/*.test.cjs tests/IOSPauses/*.test.cjs`,
`python3 -m unittest discover -s tests -p 'test_*.py' -v`, and `bash scripts/test_ios_blocking.sh` from the root.
The blocking script covers both Debug and Release, including shared pause target names.
Native preference checks are documented in `WebExt/tests/README.md`.

The app-runtime harness runs with `swift test --scratch-path build/runtime-tests`
and the same command with `-c release`. Its target compiles actual app sources
listed in the root `Package.swift`; no copies or cross-repository links are used.
Missing optional model bundles produce explicit XCTest skips; supplied invalid
bundles fail. `FLAT_BUNDLE` points to a compiled bundle for real Flat inference.
Python/Swift interoperability tests belong to dataset and run explicitly with
`SLOWTH_APP_ROOT=../mini-block uv run --locked pytest -m integration` there.

After source membership changes, run `xcodegen generate` and build both platforms
in both configurations. Verify iOS products with `verify_app_configuration.py`
and native catalogs with `verify_localization_bundles.py`. Simulator/build checks
do not qualify physical Screen Time/ReplayKit behavior or Safari smoke tests.
