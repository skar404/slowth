import Foundation
#if !PAUSE_COORDINATOR_TESTS
import DeviceActivity
#endif

/// DeviceActivity scheduling for durable ordinary pauses.
enum BlockingPauseMonitor {
    static func start(_ name: DeviceActivityName, lease: IOSPauseLease) throws {
        stopEnded(now: Date(timeIntervalSince1970: lease.started.wall))
        try schedule(name, endingAt: lease.expiresAt)
    }
    #if DEBUG
    static func register(_ name: DeviceActivityName, end: Date) throws {
        stopEnded()
        try schedule(name, endingAt: end.timeIntervalSince1970)
    }
    #endif
    private static func schedule(_ name: DeviceActivityName, endingAt expiresAt: Double) throws {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        func components(_ date: Double) -> DateComponents {
            var c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: Date(timeIntervalSince1970: date))
            c.calendar = calendar; c.timeZone = calendar.timeZone; return c
        }
        let end = ceil(expiresAt)
        let schedule = DeviceActivitySchedule(intervalStart: components(end - 900), intervalEnd: components(end), repeats: false)
        try DeviceActivityCenter().startMonitoring(name, during: schedule)
    }
    static func stop(_ names: [DeviceActivityName]) {
        DeviceActivityCenter().stopMonitoring(names)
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
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let ended = center.activities.filter { activity in
            guard activity.rawValue.hasPrefix(IOSPauseCoordinator.activityPrefix),
                  let schedule = center.schedule(for: activity), !schedule.repeats,
                  schedule.intervalEnd.year != nil, schedule.intervalEnd.month != nil, schedule.intervalEnd.day != nil,
                  let end = calendar.date(from: schedule.intervalEnd) else { return false }
            return end.addingTimeInterval(60) < now
        }
        if !ended.isEmpty { center.stopMonitoring(ended) }
    }
}
