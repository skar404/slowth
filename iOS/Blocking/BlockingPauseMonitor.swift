import Foundation
#if !PAUSE_COORDINATOR_TESTS
import DeviceActivity
#endif

extension DeviceActivityCenter {
    /// The only way to stop monitors. `stopMonitoring([])` stops *every* activity of
    /// the app: leaving Slowth with no soft app used to cancel the end of a running
    /// pause this way, so blocking came back only when Slowth was opened again.
    func stopOnly(_ names: [DeviceActivityName]) {
        if !names.isEmpty { stopMonitoring(names) }
    }
}

/// DeviceActivity scheduling for durable ordinary pauses.
enum BlockingPauseMonitor {
    /// A second end a little later: the first one is delivered once, and nothing
    /// else wakes a closed Slowth if it is lost or can't reach storage.
    private enum Kind: String, CaseIterable { case main = "", backup = ".backup" }
    static let backupDelay: TimeInterval = 30

    private static func name(_ id: String, _ kind: Kind) -> DeviceActivityName {
        DeviceActivityName(IOSPauseCoordinator.activityPrefix + id + kind.rawValue)
    }
    static func pauseID(_ activity: DeviceActivityName) -> String? {
        guard activity.rawValue.hasPrefix(IOSPauseCoordinator.activityPrefix) else { return nil }
        let id = activity.rawValue.dropFirst(IOSPauseCoordinator.activityPrefix.count)
        return String(id.hasSuffix(Kind.backup.rawValue) ? id.dropLast(Kind.backup.rawValue.count) : id)
    }
    // Kept outside SQLite: it matters exactly when the ledger can't be read.
    // One key per pause, so finishing one can't erase the mark of the next.
    private static func lastEndKey(_ id: String) -> String { "pause.lastEnd." + id }
    /// No later end will come for this pause, and the pause was not finished yet.
    static func isLastEnd(_ activity: DeviceActivityName) -> Bool {
        pauseID(activity).flatMap { AppGroup.defaults.string(forKey: lastEndKey($0)) } == activity.rawValue
    }
    /// Known without the ledger, for when it can't be read.
    static var hasRunningPause: Bool {
        AppGroup.defaults.dictionaryRepresentation().keys.contains { $0.hasPrefix("pause.lastEnd.") }
    }
    static func finished(_ id: String) { AppGroup.defaults.removeObject(forKey: lastEndKey(id)) }
    static func start(_ lease: IOSPauseLease) throws {
        stopEnded(now: Date(timeIntervalSince1970: lease.started.wall))
        try schedule(name(lease.id, .main), endingAt: lease.expiresAt)
        // Optional: a full activity budget must not refuse the pause itself.
        let hasBackup = (try? schedule(name(lease.id, .backup), endingAt: lease.expiresAt + backupDelay)) != nil
        AppGroup.defaults.set(name(lease.id, hasBackup ? .backup : .main).rawValue, forKey: lastEndKey(lease.id))
    }
    static func stopPause(_ id: String) {
        // First: iOS also reports the end of an interval that is stopped early.
        finished(id)
        stop(Kind.allCases.map { name(id, $0) })
    }
    #if DEBUG
    static func register(_ name: DeviceActivityName, end: Date) throws {
        stopEnded()
        try schedule(name, endingAt: end.timeIntervalSince1970)
    }
    #endif
    private static func schedule(_ name: DeviceActivityName, endingAt expiresAt: Double) throws {
        // Apple doesn't document whether a schedule honours the components' own time
        // zone, so they name the device's: the moment is right either way.
        func components(_ date: Double) -> DateComponents {
            let date = Date(timeIntervalSince1970: date)
            func named(in zone: TimeZone) -> DateComponents {
                var calendar = Calendar(identifier: .gregorian); calendar.timeZone = zone
                var c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
                c.calendar = calendar; c.timeZone = zone; return c
            }
            let local = named(in: .current)
            // The hour repeated when clocks go back names two moments locally.
            return local.date == date ? local : named(in: TimeZone(secondsFromGMT: 0)!)
        }
        let end = ceil(expiresAt)
        let schedule = DeviceActivitySchedule(intervalStart: components(end - 900), intervalEnd: components(end), repeats: false)
        try DeviceActivityCenter().startMonitoring(name, during: schedule)
    }
    static func stop(_ names: [DeviceActivityName]) {
        DeviceActivityCenter().stopOnly(names)
    }

    /// A pause that simply runs out is finished by reconciliation, which never
    /// unregisters its one-shot schedule, so it can stay in `activities`. iOS
    /// allows an app only 20 monitored activities; once ended pauses fill that
    /// budget every startMonitoring fails (`excessiveActivities`): new pauses
    /// fail and soft blocking falls back to blocking immediately.
    /// Only schedules whose end has passed are released, so a pause another
    /// process is starting right now is never touched.
    static func stopEnded(now: Date = Date()) {
        let center = DeviceActivityCenter()
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .current
        let ended = center.activities.filter { activity in
            guard activity.rawValue.hasPrefix(IOSPauseCoordinator.activityPrefix),
                  let schedule = center.schedule(for: activity), !schedule.repeats,
                  schedule.intervalEnd.year != nil, schedule.intervalEnd.month != nil, schedule.intervalEnd.day != nil,
                  let end = calendar.date(from: schedule.intervalEnd) else { return false }
            return end.addingTimeInterval(60) < now
        }
        center.stopOnly(ended)
    }
}
