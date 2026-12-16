#if DEBUG
import Foundation
#if !PAUSE_COORDINATOR_TESTS && canImport(DeviceActivity)
import DeviceActivity
#endif

/// Debug builds only: lifts every block for a few hours, Strict mode included,
/// so a UI test can collect real app screens. It is an overlay: settings, the
/// pause ledger and Strict mode are never changed, and the shields they ask for
/// return when it ends. Release ignores the stored window.
enum DebugBlockingOverride {
    static let duration: TimeInterval = 3 * 3600
    /// [start, end] in one value, so other processes never read half of it.
    static let storageKey = "debug.blockingOverride.v1"
    static var now: () -> Date = { Date() }

    private static var window: (start: Double, end: Double)? {
        guard let value = AppGroup.defaults.array(forKey: storageKey) as? [Double], value.count == 2 else { return nil }
        return (value[0], value[1])
    }

    /// End of the running window. Moving the clock back ends it, never extends it.
    static var activeUntil: Date? {
        guard let window, window.end - window.start <= duration else { return nil }
        let now = now().timeIntervalSince1970
        return now >= window.start && now < window.end ? Date(timeIntervalSince1970: window.end) : nil
    }
    static var isActive: Bool { activeUntil != nil }

    /// What Safari and the in-app browser receive: every rule off, nothing saved.
    static func webToggles(_ saved: [String: [String: Bool]]) -> [String: [String: Bool]] {
        isActive ? saved.mapValues { $0.mapValues { _ in false } } : saved
    }

    private static func store(start: Double, end: Double) {
        AppGroup.defaults.set([start, end], forKey: storageKey)
        AppGroup.defaults.synchronize()
    }

    #if os(iOS) || PAUSE_COORDINATOR_TESTS
    /// Not a pause name: Release and pause cleanup must not touch it.
    static let activity = DeviceActivityName("slowth.debugBlockingOverride")

    static func begin() throws {
        guard DebugMode.isEnabled else { throw IOSPauseError.unavailable }
        let start = now(), end = start.addingTimeInterval(duration)
        // Without this callback nothing would restore the shields while Slowth is closed.
        try BlockingPauseMonitor.register(activity, end: end)
        store(start: start.timeIntervalSince1970, end: end.timeIntervalSince1970)
        do { try IOSPauseCoordinator.clearShieldsForDebugOverride() }
        catch { try? self.end(); throw error }
        NotificationCenter.default.post(name: .slowthWebSettingsChanged, object: nil)
    }

    /// Close the window first, or the shield writer would still discard the restore.
    /// On failure the closed window stays stored and finishIfEnded retries.
    static func end() throws {
        guard let window else { return }
        defer { NotificationCenter.default.post(name: .slowthWebSettingsChanged, object: nil) }
        if isActive { store(start: window.start, end: window.start) }
        try IOSPauseCoordinator.restoreShieldsAfterDebugOverride()
        AppGroup.defaults.removeObject(forKey: storageKey)
        AppGroup.defaults.synchronize()
        BlockingPauseMonitor.stop([activity])
    }

    /// The system may deliver the end callback slightly early.
    static func finishIfEnded(tolerance: TimeInterval = 0) {
        if let until = activeUntil, until.timeIntervalSince(now()) > tolerance { return }
        try? end()
    }
    #endif
}
#endif
