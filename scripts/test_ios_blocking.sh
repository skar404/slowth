#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
output=$(mktemp -d)
trap 'rm -rf "$output"' EXIT
module=iOS/Blocking
for mode in Release Debug; do
    flags=(-DPAUSE_TESTS)
    if [[ "$mode" == Debug ]]; then flags+=(-DDEBUG); fi
    swiftc "${flags[@]}" Shared/PauseOnlyApps.swift tests/IOSPauses/ShieldNavigationBindingsTests.swift -o "$output/shield-navigation"
    "$output/shield-navigation"
    swiftc "${flags[@]}" Shared/PauseTargetDisplay.swift tests/IOSPauses/PauseTargetDisplayTests.swift -o "$output/target-display"
    "$output/target-display"
    swiftc "${flags[@]}" -DSHIELD_NOTIFICATION_TESTS iOS/ShieldNotifications/ShieldNotification.swift tests/IOSPauses/ShieldNotificationTests.swift -o "$output/shield-notification"
    "$output/shield-notification"
    swiftc "${flags[@]}" -DRECORDING_HEALTH_TESTS Shared/MonotonicClocks.swift Shared/RecordingHealthProbe.swift tests/IOSPauses/RecordingHealthProbeTests.swift -o "$output/recording-health"
    "$output/recording-health"
    base=("$module/IOSPauseLedger.swift" "$module/BlockingDatabase.swift" "$module/BlockingRules.swift")
    swiftc "${flags[@]}" "${base[@]}" iOS/IOSShieldPromptPresentation.swift tests/IOSPauses/ShieldPromptPresentationTests.swift -o "$output/shield-prompt"
    "$output/shield-prompt"
    swiftc "${flags[@]}" "${base[@]}" "$module/InsightsStore.swift" iOS/Insights/InsightsSummary.swift iOS/Insights/InsightsReportShared.swift \
        tests/IOSPauses/InsightsTests.swift -o "$output/insights"
    "$output/insights"
    for suite in Ledger DetectionRest Database; do
        swiftc "${flags[@]}" "${base[@]}" "tests/IOSPauses/${suite}Tests.swift" -o "$output/$suite"
        "$output/$suite"
    done
    swiftc "${flags[@]}" iOS/WebApps/WebBlockingLevel.swift tests/IOSPauses/WebBlockingLevelTests.swift -o "$output/web-levels"
    "$output/web-levels"
    swiftc "${flags[@]}" iOS/Views/SofteningWait.swift tests/IOSPauses/SofteningWaitTests.swift -o "$output/softening-wait"
    "$output/softening-wait"
    swiftc "${flags[@]}" "$module/BlockingRules.swift" tests/IOSPauses/BlockingRulesTests.swift -o "$output/rules"
    "$output/rules"
    swiftc "${flags[@]}" -DGROUPED_APPS_TESTS "$module/BlockingRules.swift" \
        Shared/PauseOnlyApps.swift tests/IOSPauses/GroupedSelectionTests.swift -o "$output/grouped-selection"
    "$output/grouped-selection"
    swiftc "${flags[@]}" -DPAUSE_COORDINATOR_TESTS "${base[@]}" Shared/WebSettingsNotifications.swift Shared/WebAppService.swift \
        "$module/IOSPauseCoordinator.swift" "$module/BlockingClock.swift" "$module/InsightsStore.swift" \
        "$module/BlockingStorage.swift" "$module/BlockingShield.swift" "$module/BlockingCoordinator.swift" "$module/BlockingPauseMonitor.swift" \
        "$module/DebugBlockingOverride.swift" tests/IOSPauses/CoordinatorTests.swift -o "$output/coordinator"
    "$output/coordinator"
    swiftc "${flags[@]}" Shared/AppLocalization.swift Shared/WebSettingsNotifications.swift Shared/SharedStore.swift Shared/MonotonicClocks.swift \
        Shared/AppGroup.swift Shared/FeatureFlags.swift Extension/NativeExtensionMessageHandler.swift \
        "$module/DebugBlockingOverride.swift" tests/IOSPauses/DebugWebOverrideTests.swift -o "$output/web-override"
    "$output/web-override"
    swiftc "${flags[@]}" Shared/AppLocalization.swift Shared/WebSettingsNotifications.swift Shared/SharedStore.swift \
        Shared/MonotonicClocks.swift Shared/AppGroup.swift Shared/FeatureFlags.swift tests/IOSPauses/StrictModeClockTests.swift -o "$output/strict-clock"
    "$output/strict-clock"
done
