#!/usr/bin/env bash
# Checks the committed gradle-wrapper.jar and the pinned distribution checksum against
# the values gradle.org publishes for the version in gradle-wrapper.properties.
set -euo pipefail
cd "$(dirname "$0")/.."
props=gradle/wrapper/gradle-wrapper.properties
version=$(sed -n 's|^distributionUrl=.*/gradle-\(.*\)-bin\.zip$|\1|p' "$props")
pinned=$(sed -n 's|^distributionSha256Sum=||p' "$props")
[[ -n "$version" && -n "$pinned" ]] || { echo "Gradle version or distributionSha256Sum missing in $props" >&2; exit 1; }

base="https://services.gradle.org/distributions/gradle-$version"
expected_jar=$(curl -fsSL "$base-wrapper.jar.sha256")
expected_bin=$(curl -fsSL "$base-bin.zip.sha256")
actual_jar=$( (sha256sum 2>/dev/null || shasum -a 256) < gradle/wrapper/gradle-wrapper.jar | cut -d' ' -f1)

[[ "$actual_jar" == "$expected_jar" ]] || { echo "gradle-wrapper.jar does not match Gradle $version" >&2; exit 1; }
[[ "$pinned" == "$expected_bin" ]] || { echo "distributionSha256Sum does not match Gradle $version" >&2; exit 1; }
echo "Gradle $version wrapper and distribution checksums verified"
