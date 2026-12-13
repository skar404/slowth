#if DEBUG && os(iOS)
import ActivityKit
import DeviceActivity
import FamilyControls
import Foundation
import ManagedSettings

/// Debug only: returns the app to a fresh install without deleting it, so
/// onboarding and the "no Screen Time" state can be tested without waiting
/// for countdowns, rests or Strict mode. Quits the app when done.
enum DebugFactoryReset {
    @MainActor
    static func run() async {
        guard DebugMode.isEnabled else { return }

        // Enforcement first, so nothing stays shielded or monitored.
        DeviceActivityCenter().stopMonitoring()
        ManagedSettingsStore().clearAllSettings()
        for name in ["group", "youtube", "instagram", "facebook", "x"] + PauseOnlyApps.targets {
            ManagedSettingsStore(named: .init("RealtimeShield." + name)).clearAllSettings()
        }
        if #available(iOS 16.2, *) {
            for activity in Activity<PauseActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            AuthorizationCenter.shared.revokeAuthorization { _ in done.resume() }
        }

        // Pause ledger, Insights and other App Group files.
        let files = FileManager.default
        if let root = files.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.identifier),
           let items = try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            for item in items where item.lastPathComponent != "Library" {
                try? files.removeItem(at: item)
            }
        }

        // Settings. Debug mode stays on so the tools are still there.
        AppGroup.defaults.removePersistentDomain(forName: AppGroup.identifier)
        AppGroup.defaults.set(true, forKey: DebugMode.storageKey)
        AppGroup.defaults.synchronize()
        if let bundleID = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
            UserDefaults.standard.synchronize()
        }

        // In-memory state still holds the old values: start over.
        exit(0)
    }
}
#endif
