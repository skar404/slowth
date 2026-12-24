#!/bin/bash
set -euo pipefail

# Archiving for "generic/platform=iOS" needs the iOS platform of the selected Xcode. GitHub images can
# carry an Xcode without it (27.3 in xcode-27 20261216.0451); xcodebuild then stops with
# "iOS 27.3 is not installed". Download the exact version only when it is missing.
version=$(xcrun --sdk iphoneos --show-sdk-version)

installed() {
  xcrun simctl list runtimes --json | python3 -c '
import json, sys
print(any(r.get("platform") == "iOS" and r.get("isAvailable") and r.get("version") == sys.argv[1]
          for r in json.load(sys.stdin)["runtimes"]))' "$version"
}

present=$(installed)
if [[ "$present" != True ]]; then
  for attempt in 1 2 3; do
    echo "Downloading the iOS $version platform, attempt $attempt"
    if xcodebuild -downloadPlatform iOS -buildVersion "$version" -architectureVariant arm64; then break; fi
    sleep "${RETRY_SECONDS:-20}"
  done
  present=$(installed)
fi
if [[ "$present" != True ]]; then
  echo "The iOS $version platform is not installed" >&2
  exit 1
fi
echo "iOS $version platform is installed"
