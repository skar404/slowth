import DeviceActivity
import FamilyControls
import Foundation

final class DeviceActivityMonitorExtension: DeviceActivityMonitor {
    // The log is the only trace of whether iOS delivered the end of a pause: a
    // random pause ID and the outcome, never app names or tokens.
    override func intervalDidStart(for activity: DeviceActivityName) {
        RTLog.activityMonitor.notice("Interval started: \(activity.rawValue, privacy: .public)")
        IOSPauseCoordinator.callback(activity)
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        let result = IOSPauseCoordinator.intervalEnded(activity)?.rawValue ?? "not a pause"
        RTLog.activityMonitor.notice(
            "Interval ended: \(activity.rawValue, privacy: .public) \(result, privacy: .public)"
        )
    }

    override func eventDidReachThreshold(
        _ event: DeviceActivityEvent.Name,
        activity: DeviceActivityName
    ) {
        super.eventDidReachThreshold(event, activity: activity)

        BlockingCoordinator.usageThreshold(event, activity: activity)
    }
}
