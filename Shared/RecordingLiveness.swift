import Foundation

/// Whether a screen recording is really running. iOS can kill the recorder, or the
/// phone can restart, without any callback: the saved flag then stays on and every
/// process would leave apps open. The recorder therefore also saves a heartbeat.
enum RecordingLiveness {
    static let flagKey = "broadcastActive"
    static let beatKey = "recordingHealth.beat"
    static let staleAfter: TimeInterval = 15

    /// Keeps counting in sleep, ignores calendar changes, restarts with the phone.
    static func uptime() -> TimeInterval {
        Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000
    }
    static func isActive(_ defaults: UserDefaults, now: TimeInterval = uptime()) -> Bool {
        defaults.bool(forKey: flagKey) && !isStale(defaults, now: now)
    }
    /// A recording started by an older version has no heartbeat: only the
    /// foreground health check can judge it.
    static func isStale(_ defaults: UserDefaults, now: TimeInterval = uptime()) -> Bool {
        guard let beat = defaults.object(forKey: beatKey) as? Double else { return false }
        return now < beat || now - beat > staleAfter
    }
}
