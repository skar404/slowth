# Flat model defaults

## Flat 18 default (2026-12-19)

Flat 18 (`flat-18-seed7-20261219`) is the shared default by explicit user choice.
It uses the same 13-class contract v9 as Flat 16, and `FlatClassifier` treats
`snapchat_spotlight` and `tiktok_video` the same way (counted as `other_app`).
Release includes only FlatDetector18 and its runtime metadata; Flat 16 and
earlier remain local Debug options. The 3-of-5 temporal policy, fail-closed
identity checks and macOS model resources are unchanged.

Training used the Flat 16 recipe (seed 7, MPS, 60 epochs, `shuffle-all`) on
23,643 train, 6,573 validation and 9,392 test frames. Best checkpoint: epoch 57,
validation BA 90.23%. Thresholds were calibrated on validation only, as for
Flat 16, and the runtime metadata is the export metadata byte for byte. The
calibrated `youtube_shorts` threshold is exactly 1.0, so a YouTube Shorts frame
counts only at a saturated probability.

Test results (regression evidence, not an independent holdout; each model with
its own thresholds):

| Scope | Flat 15 BA | Flat 16 BA | Flat 18 BA |
|---|---:|---:|---:|
| Common (no Snapchat/TikTok), 8,479 frames | 61.6% | 71.3% | 79.7% |
| All 13 classes, 9,392 frames | — | 71.3% | 76.0% |

Known limitations:

- **Old TikTok interface.** The only TikTok test session (725 frames, January
  2025, old LIVE/Explore/Following/Friends/For You layout) is recognized in
  2 of 725 frames (argmax), none above threshold; Flat 16 got 350. New-layout
  TikTok sessions are recognized. TikTok is still blocked whole by pause-only
  protection, so this does not affect shields, only the extra training signal.
- **YouTube Shorts session recall** on test is 0.45, down from 0.55 (Flat 16)
  and 0.70 (Flat 15), with no false blocks; frame recall rose to 96%.
- Instagram Reels session recall is 0.91 (Flat 16: 0.97), with no false blocks
  (Flat 16: 2). Snapchat Spotlight has 2 false blocks in the common scope.

CPU Core ML parity on 6,573 validation + 9,392 test frames: zero argmax
differences, zero threshold crossings, maximum probability error 0.00001,
identical simulated session metrics. Physical iPhone/ANE/ReplayKit behavior
remains unverified; with a threshold of 1.0, YouTube Shorts behavior is
sensitive to on-device numeric precision.

Checkpoint SHA-256: `843fade1b01c5525933b162d38b08ff8fbc729a593c8a39178ad0d29b1f2da79`.
Package SHA-256: `47e0dec447c1bc059fe6f916852d19233eb70a9c8b2f1f55d5c55ca6ac0eaf3c`.
Runtime metadata SHA-256: `15bbc8f23a31381b0d42cd8bd819b422ae6948ada9263e052e7c344b92e25356`.
Local model asset `models-flat-18-seed7-20261219`, `Slowth-models.tar.gz` SHA-256
`373b9ffc855ad7d5bcada9a3256af41478966e09b11e3c57bee1c1d5932d8adc`, is prepared
but not published; publish it before the next app release. Version and build are
unchanged.

### Flat 18 thresholds (2026-12-24, app 2026.12.4)

The exported `youtube_shorts` threshold of 1.0 came from a single validation frame of an ordinary YouTube
screen, and `facebook_reels` sat at 0.5 because ties went to the lowest value. The app now uses 0.999978
and 0.996848. `FlatClassifier.Candidate.recalibratedThresholds` applies them after the identity checks:
the weights, the exported metadata, its hash and the published model asset are unchanged. The other
thresholds are the exported ones.

The rule was written down before the calculation: replay validation recordings with their capture times and
the 3-of-5 policy, take the fewest falsely blocked recordings, then the most detected ones, and use the
middle of the widest such range in logit scale, within 0.5 to 0.99999.

| Threshold | Shorts sessions, validation | Shorts sessions, test | False blocks, validation / test |
|---|---:|---:|---:|
| `youtube_shorts` 1.0 (before) | 12 of 22 | 10 of 13 | 0 / 0 |
| `youtube_shorts` 0.999978 | 16 of 22 | 10 of 13 | 0 / 0 |

On test the gain is speed, not count: one recording triggers after 15 s instead of 170 s and two others 2-3 s
earlier. The four sessions gained on validation have only 3-4 frames each, which is weak evidence. A recording
that storage cut into 11-frame chunks counts once here; the Flat 18 session recall above counted every chunk.

Facebook Reels detections stay the same (10 of 11 and 10 of 10), with 0 and 1 false blocks before and after;
its slowest test session takes 5 s instead of 2 s. Core ML on CPU gives the same counts as PyTorch. The test
split had already been seen while the problem was being investigated, so it is a comparison, not independent
evidence. Not checked on an iPhone.

## Flat 16 (2026-12-18)

Flat 16 (`flat-16-seed7-20261218`) was prepared as the shared default; Flat 18
replaced it before any release, and Flat 16 is now a local Debug option.
It is the first Flat model on the 13-class contract v9 of the private dataset:
the eleven v8 classes plus `snapchat_spotlight` and `tiktok_video`, both
short-video surfaces. TikTok and Snapchat stay blocked whole by pause-only
protection, so the app does not use those two classes to choose a shield:
`FlatClassifier` adds their probability to `other_app` (and to the `.other` app
total). The value of the new classes is in training: TikTok frames are extra
examples of the Reels/Shorts format. Flat 11–15 bundles keep the 11-class contract
and still load. As the default, Flat 16 was the only Release model;
Flat 15 and earlier remained local Debug options. The 3-of-5 temporal policy and
fail-closed identity checks are unchanged; macOS model resources are unchanged.

Before training, 3,503 unassigned frames (87 sessions, all Instagram) were
split 30/30/40 into train/validation/test (1,044 / 1,055 / 1,404), keeping
sessions and source batches together. The 60-epoch MPS run (`shuffle-all`)
used 19,340 train, 5,757 validation and 8,577 test frames. Best checkpoint:
epoch 8, validation BA 86.10%; later epochs fit train but did not improve
validation. Most frames added since Flat 15 sit in validation/test, so the
train split covers the new data poorly.

Regression test results, each model with its own validation-calibrated thresholds:

| Scope | Frames | Flat 14 BA | Flat 15 BA | Flat 16 BA |
|---|---:|---:|---:|---:|
| Common (no Snapchat/TikTok) | 7,761 | 66.67% | 63.98% | 75.18% |
| Flat 15 test | 2,293 | — | 94.53% | 95.82% |
| Flat 14 test | 1,939 | 96.10% | — | 95.80% |
| Frames new since Flat 15 | 6,284 | — | — | 46.48% |

On the common test, false blocks fall from 10 (Flat 15) and 7 (Flat 14) to 1.
Session recall regresses: YouTube Shorts 74% → 58% (vs Flat 15), Facebook
Reels 100% → 86%; Instagram Stories improves 88% → 97%. On new frames, YouTube
Shorts, YouTube normal, Facebook normal and Instagram Reels frame recall stay
low (0–37%) for every model. TikTok has only four sessions (2/1/1), so its
metrics are not meaningful. The no-regression gates failed against both Flat 14 and
Flat 15. This is regression evidence, not an independent holdout.

CPU Core ML parity on 5,757 validation + 8,577 test frames: zero argmax
differences, maximum probability error 0.0000057519, identical simulated
temporal metrics. One validation frame crosses the `tiktok_video` threshold
(0.2591979 PyTorch vs 0.2591993 Core ML at threshold 0.2591985); the app does
not use that threshold. Physical iPhone/ANE/ReplayKit behavior remains unverified.

Checkpoint SHA-256: `d211d843bb440ff6bd69464e8d798b2c76707680adeb2f413bbc26259b1fa4ed`.
Package SHA-256: `c772b3674ca170bc21b45306aa6769f29e3085e51494e32d93130c91a7cb9dac`.
Runtime metadata SHA-256: `ae3bfb08cd90010021b0e23f1421a7ee8125b2aa106d14567f9026bc01a4a7e3`.
Local model asset `models-flat-16-seed7-20261218`, `Slowth-models.tar.gz` SHA-256
`bf0fb0b5367190b3fb52e8819c7e3d500a916d6e84c09697d4cfabb98656ed93`, is prepared
but not published; publish it before the next app release. Version and build are
unchanged.

Local verification: iOS Debug and Release simulator builds and macOS Release
build; the iOS Release bundle contains only Flat 16 in the broadcast extension.
Swift runtime tests (including the compiled Flat 16 bundle), 148 Python tests
and `release.py check` passed.

## Flat 15 historical default (2026-10-28)

Flat 15 (`flat-15-seed7-20261028`) was the shared default by explicit user choice.
Release includes only FlatDetector15 and its runtime metadata; previous models
remain selectable in local Debug builds. Explicit saved Debug selections still
win when Debug is enabled. Selection remains frozen at broadcast start.
macOS model resources, the 11-class contract, 3-of-5 temporal policy and fail-closed
identity checks are unchanged.

The 60-epoch run used 17,682 train frames per epoch (`shuffle-all`), 2,682 validation
and 2,293 test frames. Best checkpoint: epoch 39, validation BA 94.522892%.
On the same current test, Flat 14 to Flat 15 BA is 95.783173% to 94.532147%;
false blocks remain zero. New-batch BA improves 95.068299% to 99.425121%.
The no-regression gate failed on BA and Facebook Reels simulated p95 (0.50 to
0.75 seconds). This is regression evidence, not an independent holdout.
Three old Reels test frames were removed before this run; comparisons use the
same surviving frames for both models, not the historical aggregate scores.

CPU Core ML parity passed on all 4,975 validation/test frames: zero argmax and
threshold differences, identical simulated temporal metrics, maximum probability
error 0.0000064969. Physical iPhone/ANE/ReplayKit behavior remains unverified.

Checkpoint SHA-256: `6b82cab92010a3f4814c6957ce60126460504a2926b2c22dd70ead358d998828`.
Package SHA-256: `86e41923fb8349e0878128db6603fd8609930d32cacd4bf5c11481ad9373ef26`.
Runtime metadata SHA-256: `6c99991c66cc6deee7d31794a0b1846198f44170dc8c14dce7ebaaa0e142540d`.

This is a local default change prepared for version/build 2026.10.7 / 28. A future
upload requires publication of the newly pinned Flat 15 model asset.
Existing GitHub releases and Apple uploads are unchanged.

Local verification passed: Debug/Release iOS and macOS Release builds, 8 Swift
selection/inference tests, 83 release tests and 5 configuration tests. The final
iOS Release bundles contain only Flat 15 in the broadcast extension, no models
in the host, and version/build 2026.10.7 / 28 across all seven bundles.
The 34 App Store release texts are copied unchanged from 2026.10.6.

## Flat 14 historical default (2026-10-28)

Flat 14 (`flat-14-seed7-20261028`) is the shared default by explicit user choice,
prioritizing the observed reduction in false blocks despite the temporal regressions
below. Release includes its package and metadata. Existing explicit Debug selections
and the backend frozen at broadcast start are preserved. macOS model resources are
unchanged. Release assets contain only Flat 14; previous models remain local Debug options.

The 60-epoch MPS run used 17,213 train frames once per epoch (`shuffle-all`),
2,325 validation and 1,942 test frames. Best checkpoint: epoch 27, validation BA
94.9272%. Snapchat remains canonical but is excluded from the 11-class snapshot.

Promotion gates failed: common-test BA 96.022193% → 96.021195%, old-test BA
96.070110% → 95.881960%; Shorts session recall 77.78% → 66.67% on common test
and 71.43% → 57.14% on old test; Shorts simulated p95 delay 1.25 → 2.50 seconds
on both. False blocks improved 1 → 0. New-test Shorts recall improved
97.41% → 99.14%, but these 116 frames contain only Shorts; new ordinary screens
were assigned to train. This is regression evaluation, not an independent holdout.

Core ML CPU parity passed on all 4,267 validation/test frames with zero argmax
or threshold differences and identical simulated temporal metrics (max error
0.0000047684). It does not qualify physical iPhone/ANE/ReplayKit behavior.

Resources: `Models/exports/flat-14-seed7-20261028/ios-resources/FlatDetector14.mlpackage`
and `RealtimeShield/FlatDetector14Metadata.json`. Checkpoint SHA-256:
`fa0f681960bb02a60d008df8735c3d48433416e0915ddfc55fe7226c2b87cdeb`;
package: `a75bb25d4187800e88f1da8fd5a7a2b943fb33e6dbe4a79c5b2a81123aef30c1`;
metadata: `59d058f4ce0c63fb3395065902f100a13a4ae7010d507fcc54d0e0dbd436aacf`.

The original Debug-candidate builds and CPU parity checks passed. They do not
prove physical iPhone/ANE/ReplayKit behavior. Promotion uses version 2026.10.6,
build 27; current release evidence is recorded by the signed GitHub workflow.
Full local report: `docs/flat-14-experiment.md` in the private `slowth-dataset` repository.

## Flat 13 (historical default)

Before Flat 14 promotion, `ModelSettings.defaultBackend` was `.flat13`. Release loaded Flat 13;
Debug uses it unless an explicit saved model selection is active. Flat 11 and
Flat 12 remained selectable alternatives at that time. The selected backend is frozen at broadcast start.
The class contract, temporal policy and fail-closed identity checks are unchanged.

Resources: `Models/exports/flat-13-seed7-20261027/ios-resources/FlatDetector13.mlpackage`
and `RealtimeShield/FlatDetector13Metadata.json`. Release includes all three Flat
packages in the broadcast extension and no models in the host. macOS model resources
are unchanged; the shared default and Debug picker also identify Flat 13 there.

Checkpoint SHA-256: `19e8b98bd570dbf99f19da7f3a5bce9a47c42fcff5f654f895e2724a75542bcb`.
Package SHA-256: `8a1bcb509ca73902fa1056bc5743acc210baa3c09ce1b07bf04d81b0ab2d58e3`.
Metadata SHA-256: `35211614cd836f8ef6c074edf0df80256bf41fed469bb89a51cb3d5fc020fc1e`.

Trained for 60 epochs, 16,582 train frames once per epoch, best epoch 47.
Validation BA: 93.1204%. Common regression test (1,826 frames): Flat 12 BA 92.7772%,
Flat 13 BA 96.0701%. This is not an independent holdout. Temporal regressions remain:
Instagram Stories session recall 90.91% → 63.64%, Instagram Reels 93.33% → 86.67%,
and old-test false blocks 0 → 1. Promotion was explicitly requested after these results.
Core ML CPU parity passed on 2,215 validation + 1,826 test frames: max error
0.000004828, zero argmax/threshold differences, identical simulated temporal metrics.
Physical iPhone/ANE/ReplayKit behavior is not verified by these checks.

Local model archive: `build/models-flat11-flat12-flat13-20261028/Slowth-models.tar.gz`.
The matching automatic-release pin is `models-flat11-flat12-flat13-20261028`;
this asset has not been published. Local pack/install/hash verification passed.
No app version/build bump, device installation, or App Store upload is part of this change.

Verification: Debug and Release iOS Simulator builds passed. Actual bundles contain
Flat 13 with matching weights/metadata; Release host has no models and the broadcast
extension has the three Flat models. 17 Swift selection/inference tests and 42 Python
tests (plus 48 subtests) passed. Model pack/install verification and changed-file
whitespace checks passed. Generated version/build remain 2026.10.6 / 26.
The existing unrelated `iOS/Info-Release.plist` derivation remains stale; model resource
hash checks pass. Reconcile that separate plist change before release publication.

## Flat 12 (2026-10-27, historical default)

Flat 12 (`flat-12-seed7-20261027`) was the shared application default on all
devices. `ModelSettings.defaultBackend` selects it for both the host and broadcast
extension; the extension freezes its choice at broadcast start. This supersedes
the earlier notched-iPhone-only selection.

Explicit saved Debug selections still override the default while Debug is enabled.
Release ignores Debug choices. Flat 11 remains available for Debug comparison.
Both models support the same 11 classes and retain the existing 3-of-5 policy
and fail-closed load guards.

Flat 12 identity: `flat-12-seed7-20261027`, checkpoint SHA-256
`83179b7136df664691eb391a11b18a3f682365d87c4aa488265743a0329a53ed`;
package SHA-256 `93e04140935d04ed69b16c416c0c273f3a8037ece821391f795b52f3c6b6259a`;
runtime metadata SHA-256 `d117451e29c1cf4c3f004e049f1c040abc44ec6ec6a0b5dfcc8b2275b91cbeab`.
Resources: `Models/exports/flat-12-seed7-20261027/ios-resources/FlatDetector12.mlpackage`
and `RealtimeShield/FlatDetector12Metadata.json`. The existing Flat 11 resources
and hashes remain unchanged. Release bundles both in the broadcast extension and
neither in the host; Debug includes both plus its historical alternatives.

Core ML CPU parity passed on 2,084 validation and 1,716 test frames with zero
argmax/threshold mismatches and identical simulated temporal metrics (maximum
probability error 0.000004352). The common regression test yielded BA 96.13%,
zero false blocks, and iPhone 13 Pro Max Reels detection in 2/2 recordings with
simulated p95 delay 0.5 seconds. Two recordings do not qualify all notched devices;
there is no normal-use screen test on that device or independent holdout.
Physical iPhone/ANE/ReplayKit checks remain outstanding.

Debug/Release Simulator builds, model bundle checks, 15 Swift checks (including
compiled inference for both defaults), and five Python configuration checks passed.
The local two-model asset is `build/models-flat11-flat12-notch-20261027/Slowth-models.tar.gz`;
its pack/install/identity round trip passed. Release tooling now requires the new
`models-flat11-flat12-notch-20261027` asset, which has not been published. No phone
installation or App Store upload was performed.

An existing unrelated release-resource check is stale: `iOS/Info.plist` has local
labeler connection entries not present in `iOS/Info-Release.plist`. This task did
not propagate those Debug-related networking entries into Release; reconcile that
separate change before release preparation. Model metadata checks passed.

## Debug candidate added 2026-10-27

The Debug model picker also offers **Flat 11 · iPhone 13 Pro Max · 2026-10-26**
(`flat11IPhone13ProMax`). It remains a manual candidate; automatic defaults are
described above.
Choose the candidate before starting a new broadcast; selection is frozen for that
broadcast. Turning Debug off restores the default. This is a model trained on the
full expanded dataset, including the new iPhone 13 Pro Max recordings, not a
device-restricted model.

Candidate: `flat-11-seed7-iphone13promax-20261026`, 60 epochs, seed 7, selected epoch
35, validation balanced accuracy 0.9172467944. Snapshot counts are 15,868 train,
2,084 validation, 1,716 test. The checkpoint SHA-256 is
`938264c7f06e1fa0f3991a74f059eaa239e269edf128f68e5979b0082b7d5f78`.
Core ML package SHA-256 is
`9275048e2e85303e8cdc6174028d9b01e2e3f79b68368bfdaaff01dc9c22b4d3`.
Metadata SHA-256 is pinned independently in `FlatClassifier.Candidate`.

Local assets live in
`data-model/exports/flat-11-seed7-iphone13promax-20261026/ios-resources/` as
`FlatDetectorIPhone13ProMax.mlpackage` and `FlatDetectorIPhone13ProMaxMetadata.json`.
They are excluded from Release and are not part of the published default model
asset. Missing local candidate resources fail loading; they do not silently load
the default as if it were the candidate. No app version/build increment is needed
for this local Debug addition.

PyTorch/Core ML CPU parity passed on all 2,084 validation and 1,716 test frames:
zero argmax mismatches, zero threshold crossings, identical temporal metrics;
maximum error 0.000004888. The private export contains `parity.json`.
This verifies conversion, not improvement over the default. A quality comparison
against the default and physical iPhone/ANE/ReplayKit checks remain outstanding.
The new device's test data has no normal-use screens, so it cannot establish the
false-block rate on that device. There is no independent holdout.

## Original default

On 2026-10-15 the user explicitly selected `flat-11-seed7-20261015` as the application default. `DebugModelSettings.defaultBackend` selected it at that time; Release ignores saved Debug choices. Cascade V10 remains available in Debug. Existing explicitly saved Debug selections are preserved.

The frozen checkpoint is `data-model/epochs/experiments/flat-11-seed7-20261015/flat-calibrated.pt`, SHA-256 `ec5e7d29cd7ed29966d87cac3dfd08aec022a8878e5b595b0e5753ed2873f785`. Core ML package SHA-256: `4d672879ea1f33e8ddbad369b67d26e048e09836522e2eaad561dbf55b1f7a1e`. The runtime metadata is pinned in `FlatClassifier.swift`; it includes the exact class order, six validation thresholds and qualification status. The model creator metadata is checked at load time.

The model receives RGB 192 × 384 and returns 11 softmax probabilities directly. There is no routing gate or route-change evidence reset. Disabled apps have zero detection scores. The existing 3-of-5 window runs every 0.25 seconds and resets after gaps over 1.25 seconds. Release contains only FlatDetector and its compact metadata in the broadcast extension; the host has no model copies.

## Verification

- PyTorch/Core ML CPU parity: all 1,941 validation and 1,567 test images. Zero argmax differences, zero threshold crossings, identical session metrics. Maximum probability error 0.000004411. Report: `data-model/exports/flat-11-seed7-20261015/parity.json`.
- Debug and Release iOS Simulator builds succeeded, with actual bundle model/metadata checks.
- Swift Debug/Release tests cover selection, direct class scores, disabled apps, malformed outputs, compiled model loading and CPU inference.
- Python tests cover the flat training contract, app resource configuration and release asset verification; web tests cover current-model highlighting.

This remains experimental: no independent holdout, one training seed, no physical iPhone/ANE/ReplayKit qualification. Compared with V10 on the reused regression set, balanced accuracy improved (97.13% vs 95.58%) but Instagram Stories and Facebook Stories session recall regressed (50% vs 62.5%, and 80% vs 100%). Promotion does not remove these limitations.

## Original Flat 11 release asset (historical)

The local pinned model asset is `build/models-flat-11-seed7-20261015/Slowth-models.tar.gz`. `automatic.py` references `models-flat-11-seed7-20261015`; this GitHub model release has **not** been published. Before an app release, publish and verify the signed model asset using the existing model release process. Archive creation is deterministic so its digest survives regeneration. No App Store upload, version/build increment or phone installation was performed as part of this change.

Training exports and tools live in the private `slowth-dataset` repository; the app imports only pinned resources into ignored `Models/exports`. Historical `data-model/...` paths in this document identify original experiment records, not current build inputs. Public source and runtime metadata alone do not contain the model weights; clean builds need the matching asset.
