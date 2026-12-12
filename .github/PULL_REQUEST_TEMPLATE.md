## What changed

<!-- One topic per pull request. What does it do, and why? -->

## How it was checked

<!-- Commands you ran, and what you verified by hand. Say plainly what was not tested, for example "not tested on a device". -->

- [ ] Tests added or updated for changed behavior
- [ ] `node --test WebExt/tests/*.test.cjs tests/IOSPauses/*.test.cjs` (website filters, pause policy)
- [ ] Website regenerated and checked with `scripts/render_slowth.py` and `scripts/check_slowth.py` (only if `website/` changed)
- [ ] New files added to `PUBLIC_FILES` or `PUBLIC_DIRS` in `scripts/release_tools/core.py`
- [ ] No model weights, training data, device logs, signing material or local machine paths

See [CONTRIBUTING.md](https://github.com/skar404/slowth/blob/main/CONTRIBUTING.md) for the full list of checks.
