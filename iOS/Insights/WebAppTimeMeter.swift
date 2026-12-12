#if os(iOS)
import UIKit

/// Measures foreground time in one Slowth web app for Insights. Time is
/// written only when Insights is on; counting stops while the app is in the
/// background or the browser is covered.
@MainActor
final class WebAppTimeMeter {
    private let service: String
    private var visible = false
    private var since: Date?
    private var observers: [NSObjectProtocol] = []

    init(service: String) {
        self.service = service
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.flush(keepRunning: false) }
        })
        observers.append(center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.visible else { return }
                self.since = Date()
            }
        })
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    func setVisible(_ value: Bool) {
        if value {
            visible = true
            if since == nil { since = Date() }
        } else {
            flush(keepRunning: false)
            visible = false
        }
    }

    private func flush(keepRunning: Bool) {
        guard let start = since else { return }
        let now = Date()
        since = keepRunning ? now : nil
        let seconds = Int(now.timeIntervalSince(start).rounded())
        // Ignore clock jumps and sessions left open for hours by mistake.
        guard (1...(4 * 3600)).contains(seconds) else { return }
        let metric = InsightsMetric.webAppSeconds(service)
        Task.detached(priority: .utility) { Insights.record(metric, count: seconds, at: now) }
    }
}
#endif
