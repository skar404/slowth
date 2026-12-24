#if os(iOS) && canImport(DeviceActivity) && canImport(FamilyControls)
import DeviceActivity
import FamilyControls
import ManagedSettings
import Foundation

/// Arms a fresh one-shot Device Activity event for the selected YouTube app.
/// A unique name on every arm prevents a delayed callback from an older app
/// transition from applying the shield during a newer Slowth session.
enum SoftYouTubeActivityMonitoring {
    static let thresholdSeconds = BlockingRules.softUsageSeconds

    private static let activityPrefix = "softYouTubeRestore."
    private static let eventPrefix = "youtubeUsageThreshold."
    private static let legacyActivityName = "softYouTubeRestore"
    private static let retiredInstagramActivityName = "instagramUsageObservation"

    @discardableResult
    static func start() -> Bool {
        let state = SharedStore.snapshot()
        guard BlockingRules.decide(BlockingCoordinator.softContext(state), .monitorEligibility).monitor == .start,
              let data = state.youtubeSelectionData,
              let selection = try? JSONDecoder().decode(
                  FamilyActivitySelection.self,
                  from: data
              ),
              selection.applicationTokens.count == 1 else {
            stop()
            RTLog.activityMonitor.notice(
                "Soft YouTube monitor not armed — current state is ineligible"
            )
            return false
        }

        stop()

        let generation = UUID().uuidString
        let activity = DeviceActivityName(activityPrefix + generation)
        let eventName = DeviceActivityEvent.Name(eventPrefix + generation)
        let schedule = DeviceActivitySchedule(
            intervalStart: DateComponents(hour: 0, minute: 0, second: 0),
            intervalEnd: DateComponents(hour: 23, minute: 59, second: 59),
            repeats: true
        )
        let event: DeviceActivityEvent
        if #available(iOS 17.4, *) {
            event = DeviceActivityEvent(
                applications: selection.applicationTokens,
                threshold: DateComponents(second: thresholdSeconds),
                includesPastActivity: false
            )
        } else {
            // The unique event name gives iOS 16–17.3 a fresh counter even
            // though includesPastActivity is unavailable on those versions.
            event = DeviceActivityEvent(
                applications: selection.applicationTokens,
                threshold: DateComponents(second: thresholdSeconds)
            )
        }

        SharedStore.setSoftYouTubeMonitorGeneration(generation)
        BlockingPauseMonitor.stopEnded()
        do {
            try DeviceActivityCenter().startMonitoring(
                activity,
                during: schedule,
                events: [eventName: event]
            )
            RTLog.activityMonitor.notice(
                "Soft YouTube monitor armed for \(thresholdSeconds, privacy: .public)s of YouTube use; generation=\(generation, privacy: .public)"
            )
            return true
        } catch {
            _ = SharedStore.clearSoftYouTubeMonitorGeneration(ifMatching: generation)
            RTLog.activityMonitor.error(
                "Could not arm soft YouTube monitor: \(String(describing: error), privacy: .public)"
            )
            return false
        }
    }

    static func stop() {
        let center = DeviceActivityCenter()
        let activities = center.activities.filter { activity in
            activity.rawValue == legacyActivityName
                || activity.rawValue.hasPrefix(activityPrefix)
                || activity.rawValue == retiredInstagramActivityName
        }
        if !activities.isEmpty {
            center.stopOnly(activities)
            RTLog.activityMonitor.notice(
                "Stopped \(activities.count, privacy: .public) soft/retired monitor(s)"
            )
        }
        SharedStore.setSoftYouTubeMonitorGeneration(nil)
        SharedStore.clearRetiredDeviceActivityState()
    }

    static func generation(
        for activity: DeviceActivityName,
        event: DeviceActivityEvent.Name
    ) -> String? {
        guard activity.rawValue.hasPrefix(activityPrefix),
              event.rawValue.hasPrefix(eventPrefix) else {
            return nil
        }
        let activityGeneration = String(activity.rawValue.dropFirst(activityPrefix.count))
        let eventGeneration = String(event.rawValue.dropFirst(eventPrefix.count))
        guard !activityGeneration.isEmpty, activityGeneration == eventGeneration else {
            return nil
        }
        return activityGeneration
    }

    static func stop(activity: DeviceActivityName, generation: String) {
        DeviceActivityCenter().stopOnly([activity])
        _ = SharedStore.clearSoftYouTubeMonitorGeneration(ifMatching: generation)
    }
}
/// While a recording runs, selected apps are open and only the recorder closes them.
/// If iOS kills it, or the phone restarts, nothing else wakes Slowth. So one minute
/// of use of those apps wakes the monitor extension, which checks the recorder.
enum RecordingWatchMonitoring {
    static let prefix = "recordingWatch.v1."
    static func owns(_ activity: DeviceActivityName) -> Bool { activity.rawValue.hasPrefix(prefix) }

    /// Set when iOS refused the watch; the recorder asks again while it runs.
    private static let missingKey = "recordingWatch.missing"
    static var isMissing: Bool { AppGroup.defaults.bool(forKey: missingKey) }

    /// The previous watch goes only after the new one is registered, and only the ones
    /// seen before it: two processes doing this at once must not stop each other's.
    /// One that already fired waits for tomorrow; it gives up its slot only if there is
    /// no other.
    static func start(replacing fired: DeviceActivityName? = nil) {
        let state = SharedStore.snapshot()
        var applications = Set<ApplicationToken>()
        var categories = Set<ActivityCategoryToken>()
        for target in IOSPauseCoordinator.apps {
            guard let data = IOSPauseCoordinator.selection(target, state: state),
                  let selection = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) else { continue }
            applications.formUnion(selection.applicationTokens)
            categories.formUnion(selection.categoryTokens)
        }
        guard !applications.isEmpty || !categories.isEmpty else { stop(); return }
        let threshold = DateComponents(minute: 1)
        let event: DeviceActivityEvent
        var start = DateComponents(hour: 0, minute: 0, second: 0)
        var end = DateComponents(hour: 23, minute: 59, second: 59)
        if #available(iOS 17.4, *) {
            event = DeviceActivityEvent(applications: applications, categories: categories,
                                        threshold: threshold, includesPastActivity: false)
        } else {
            event = DeviceActivityEvent(applications: applications, categories: categories, threshold: threshold)
            // Older iOS counts all use since the interval began. From midnight, a minute
            // used earlier today would fire at once, and every new check after it.
            let calendar = Calendar.current, now = Date()
            start = calendar.dateComponents([.hour, .minute], from: now)
            end = calendar.dateComponents([.hour, .minute], from: now.addingTimeInterval(-60))
        }
        let schedule = DeviceActivitySchedule(intervalStart: start, intervalEnd: end, repeats: true)
        BlockingPauseMonitor.stopEnded()
        do {
            // Fresh names give every check its own counter.
            let id = UUID().uuidString
            let center = DeviceActivityCenter(), name = DeviceActivityName(prefix + id)
            let previous = center.activities.filter(owns)
            let events = [DeviceActivityEvent.Name(id): event]
            do { try center.startMonitoring(name, during: schedule, events: events) }
            catch {
                guard let fired else { throw error }
                stop(fired)
                try center.startMonitoring(name, during: schedule, events: events)
            }
            AppGroup.defaults.removeObject(forKey: missingKey)
            center.stopOnly(previous)
        } catch {
            AppGroup.defaults.set(true, forKey: missingKey)
            RTLog.activityMonitor.error("Could not arm the recording watch: \(String(describing: error), privacy: .public)")
        }
    }
    static func stop() {
        AppGroup.defaults.removeObject(forKey: missingKey)
        let center = DeviceActivityCenter()
        center.stopOnly(center.activities.filter(owns))
    }
    /// Only the watch that fired: a newer recording may have its own by now.
    static func stop(_ activity: DeviceActivityName) { DeviceActivityCenter().stopOnly([activity]) }
}

/// A single activity owns one independently consumed event per soft app.
enum GroupedSoftActivityMonitoring {
    static let prefix = "groupedSoft.v2."
    static func start(_ session: GroupedSoftSession<ApplicationToken>) -> Bool {
        let schedule = DeviceActivitySchedule(intervalStart: DateComponents(hour: 0, minute: 0, second: 0),
            intervalEnd: DateComponents(hour: 23, minute: 59, second: 59), repeats: true)
        let events = Dictionary(uniqueKeysWithValues: session.events.map { id, token in
            let event: DeviceActivityEvent
            if #available(iOS 17.4, *) {
                event = DeviceActivityEvent(applications: [token], threshold: DateComponents(second: BlockingRules.softUsageSeconds),
                                            includesPastActivity: false)
            } else {
                event = DeviceActivityEvent(applications: [token], threshold: DateComponents(second: BlockingRules.softUsageSeconds))
            }
            return (DeviceActivityEvent.Name(id), event)
        })
        BlockingPauseMonitor.stopEnded()
        do {
            try DeviceActivityCenter().startMonitoring(.init(prefix + session.generation), during: schedule, events: events)
            return true
        } catch {
            RTLog.activityMonitor.error(
                "Could not arm grouped soft monitor (\(DeviceActivityCenter().activities.count, privacy: .public) activities): \(String(describing: error), privacy: .public)"
            )
            return false
        }
    }
    static func isArmed(_ generation: String) -> Bool {
        DeviceActivityCenter().activities.contains { $0.rawValue == prefix + generation }
    }
    static func stop(except current: () -> Set<String>) {
        let center = DeviceActivityCenter()
        center.stopOnly(center.activities.filter { 
            self.generation($0).map { !current().contains($0) } == true
        })
    }
    static func stop(generation: String? = nil) {
        let center = DeviceActivityCenter()
        center.stopOnly(center.activities.filter {
            generation == nil
                ? $0.rawValue.hasPrefix(prefix) : $0.rawValue == prefix + generation!
        })
    }
    static func generation(_ activity: DeviceActivityName) -> String? {
        guard activity.rawValue.hasPrefix(prefix) else { return nil }
        return String(activity.rawValue.dropFirst(prefix.count))
    }
}
#endif
