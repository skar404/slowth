import Foundation

/// The pause before anything gets less strict: removing a protected app or
/// category, turning a site off or making it softer, or one softer level for
/// every site. After one full wait the next ones are skipped for a short
/// window, so several removals in a row don't each make you wait.
/// Strict mode still refuses all of them; this only shapes the wait.
enum SofteningWait {
    static let seconds: TimeInterval = 3
    static let window: TimeInterval = 30
    static let key = "softening.waivedUntil"

    static func isWaived(now: Date = Date(), defaults: UserDefaults = .standard) -> Bool {
        guard let until = defaults.object(forKey: key) as? Date else { return false }
        // A clock moved back must not leave the window open for long.
        return until > now && until.timeIntervalSince(now) <= window
    }

    /// Opens the window after a full wait. Confirming inside the window doesn't
    /// extend it, so the wait returns 30 s after the first one.
    static func didWait(now: Date = Date(), defaults: UserDefaults = .standard) {
        guard !isWaived(now: now, defaults: defaults) else { return }
        defaults.set(now.addingTimeInterval(window), forKey: key)
    }

    /// Seconds left to wait for a pause that began at `started`.
    static func remaining(since started: Date, now: Date = Date(), waived: Bool) -> TimeInterval {
        waived ? 0 : max(0, seconds - now.timeIntervalSince(started))
    }
}
