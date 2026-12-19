import Foundation

enum DebugMode {
    static let storageKey = "debugModeEnabled"
    static let requiredVersionTapCount = 15
    static let shieldDiagnosticsStorageKey = "debugShieldDiagnosticsEnabled"

    static var shieldDiagnosticsEnabled: Bool {
        isEnabled && AppGroup.defaults.bool(forKey: shieldDiagnosticsStorageKey)
    }

    static var isEnabled: Bool {
        resolve(stored: AppGroup.defaults.bool(forKey: storageKey))
    }

    static func resolve(stored: Bool) -> Bool {
        #if DEBUG
        return stored
        #else
        return false
        #endif
    }
}

enum FeatureFlags {
    static let tipsOverrideStorageKey = "featureFlags.tipsEnabled"
    static let insightsOverrideStorageKey = "featureFlags.insightsEnabled"

    // Donations are available in production builds.
    private static let tipsEnabledInProduction = true

    // Overrides are available only while the hidden debug mode is active.
    static var tipsEnabled: Bool {
        tipsEnabledInProduction || (
            DebugMode.isEnabled && AppGroup.defaults.bool(forKey: tipsOverrideStorageKey)
        )
    }

    // Insights is not shipped yet: Release builds also leave out its Screen Time
    // report extension (see project.yml), so it can only be tried in Debug.
    private static let insightsEnabledInProduction = false

    static var insightsEnabled: Bool {
        insightsEnabledInProduction || (
            DebugMode.isEnabled && AppGroup.defaults.bool(forKey: insightsOverrideStorageKey)
        )
    }
}
