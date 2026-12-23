import Foundation
#if !PAUSE_COORDINATOR_TESTS
import FamilyControls
import ManagedSettings
#endif

/// The only system Shield writer. Call from the coordinator's transaction;
/// never use this adapter to bypass pause/rest validation.
enum BlockingShield {
    static func write(_ target: String, selection: FamilyActivitySelection?, allowSoftDeferral: Bool = true) {
        #if DEBUG
        // Every process writes shields here, so this one check covers them all.
        let selection = DebugBlockingOverride.isActive ? nil : selection
        #endif
        // Also guard stale extension requests. An unsupported write must not
        // replace an existing valid shield or reach ManagedSettings.
        // Past 50 apps iOS silently shields nothing at all, so keep the last valid shield.
        guard BlockingRules.supportsApplicationCount(selection?.applicationTokens.count ?? 0),
              BlockingRules.supportsCategoryCount(selection?.categoryTokens.count ?? 0) else { return }
        if GroupedApps.isEnabled && target == "apps" {
            if GroupedApps.usesAppSettings {
                var protected = selection
                if allowSoftDeferral && !SharedStore.snapshot().broadcastActive {
                    let pending = Set(GroupedApps.softSession.flatMap { $0.pending == true ? nil : $0 }?.events.values.map { $0 } ?? [])
                    protected?.applicationTokens.subtract(pending.intersection(GroupedApps.softTokens))
                }
                write("group", selection: protected)
                write("youtube", selection: nil)
                return
            }
            var general = selection
            var soft = GroupedApps.softSelection
            soft?.applicationTokens.formIntersection(selection?.applicationTokens ?? [])
            if let soft { general?.applicationTokens.subtract(soft.applicationTokens) }
            write("group", selection: general)
            let state = SharedStore.snapshot()
            let deferred = allowSoftDeferral && !state.broadcastActive && state.softYouTubeBlockingEnabled && state.youtubeShieldRestoreDeferred
            write("youtube", selection: selection == nil || deferred ? nil : soft)
            return
        }
        let store = ManagedSettingsStore(named: .init("RealtimeShield.\(target)"))
        if selection == nil, store.shield.applications == nil, store.shield.applicationCategories == nil { return }
        store.shield.applications = selection.flatMap { $0.applicationTokens.isEmpty ? nil : $0.applicationTokens }
        store.shield.applicationCategories = selection.flatMap { $0.categoryTokens.isEmpty ? nil : .specific($0.categoryTokens) }
    }
}
