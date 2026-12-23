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

/// Strict mode counts its 24 hours on a clock the date setting can't move. After a
/// restart that clock begins again, so only then is the calendar trusted.
struct StrictModeClock: Equatable {
    static let duration: TimeInterval = 24 * 3600
    struct Now {
        var wall: TimeInterval
        var uptime: TimeInterval
        /// Extensions may not be allowed to read it.
        var boot: String?
        static func current() -> Now {
            var bytes = [CChar](repeating: 0, count: 128)
            var size = bytes.count
            let read = sysctlbyname("kern.bootsessionuuid", &bytes, &size, nil, 0) == 0
            return Now(wall: Date().timeIntervalSince1970, uptime: RecordingLiveness.uptime(),
                       boot: read ? String(cString: bytes) : nil)
        }
    }
    /// The saved end this anchor belongs to; another end means the anchor is stale.
    var until: TimeInterval
    var left: TimeInterval
    var wall: TimeInterval
    var uptime: TimeInterval
    var boot: String?

    func isSameBoot(_ now: Now) -> Bool {
        if let boot, let current = now.boot { return boot == current }
        return now.uptime >= uptime
    }

    static func resolve(until: TimeInterval, anchor: StrictModeClock?, now: Now) -> StrictModeClock? {
        guard var clock = anchor, clock.until == until else {
            // Also a lock saved by an older version: it keeps its calendar end.
            let left = min(until - now.wall, duration)
            guard left > 0 else { return nil }
            return .init(until: until - now.wall > duration ? now.wall + left : until,
                         left: left, wall: now.wall, uptime: now.uptime, boot: now.boot)
        }
        let sameBoot = clock.isSameBoot(now)
        let left = clock.left - max(0, sameBoot ? now.uptime - clock.uptime : now.wall - clock.wall)
        guard left > 0 else { return nil }
        let end = now.wall + left
        // Small corrections are network time, not somebody changing the date.
        let moved = abs(end - until) > 5
        if !sameBoot || moved || (clock.boot == nil && now.boot != nil) {
            clock = .init(until: moved ? end : until, left: left, wall: now.wall, uptime: now.uptime, boot: now.boot)
        }
        return clock
    }
}

extension StrictModeClock {
    init?(_ value: [String: Any]) {
        guard let until = value["until"] as? Double, let left = value["left"] as? Double,
              let wall = value["wall"] as? Double, let uptime = value["uptime"] as? Double else { return nil }
        self.init(until: until, left: left, wall: wall, uptime: uptime, boot: value["boot"] as? String)
    }
    var dictionary: [String: Any] {
        var value: [String: Any] = ["until": until, "left": left, "wall": wall, "uptime": uptime]
        value["boot"] = boot
        return value
    }
}
