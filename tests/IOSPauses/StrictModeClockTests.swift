import Foundation

@main enum StrictModeClockTests {
    static func main() throws {
        let hour = 3600.0
        func now(_ wall: Double, _ uptime: Double, _ boot: String? = "a") -> StrictModeClock.Now {
            .init(wall: wall, uptime: uptime, boot: boot)
        }
        func resolve(_ clock: StrictModeClock, _ now: StrictModeClock.Now) -> StrictModeClock? {
            StrictModeClock.resolve(until: clock.until, anchor: clock, now: now)
        }
        let start = 1_000_000.0
        let lock = StrictModeClock.resolve(until: start + 24 * hour, anchor: nil, now: now(start, 100))!
        precondition(lock.until == start + 24 * hour && lock.left == 24 * hour)
        precondition(StrictModeClock(lock.dictionary) == lock)

        // Ordinary time: nothing is rewritten, and it ends after exactly 24 hours.
        precondition(resolve(lock, now(start + hour, 100 + hour)) == lock)
        precondition(resolve(lock, now(start + 24 * hour - 1, 100 + 24 * hour - 1)) != nil)
        precondition(resolve(lock, now(start + 24 * hour, 100 + 24 * hour)) == nil)

        // The date moved a day forward: 23 hours are still left, shown in the new dates.
        let forward = resolve(lock, now(start + 25 * hour, 100 + hour))!
        precondition(forward.until == start + 48 * hour && forward.left == 23 * hour)
        // Moved back again: still the same 23 hours.
        let back = resolve(forward, now(start + hour, 100 + hour))!
        precondition(back.until == start + 24 * hour)
        // Moved back only: the lock doesn't get longer.
        precondition(resolve(lock, now(start - 100 * hour, 100 + 24 * hour)) == nil)

        // A restart: calendar time counts, also with the phone off for days.
        for boot in ["b", nil] as [String?] {
            let restarted = resolve(lock, now(start + 2 * hour, 10, boot))!
            precondition(restarted.left == 22 * hour && restarted.until == lock.until && restarted.uptime == 10)
            precondition(resolve(lock, now(start + 72 * hour, 10, boot)) == nil)
        }
        // Known different boots win over an uptime that already caught up.
        precondition(resolve(lock, now(start + 72 * hour, 5000, "b")) == nil)
        // Changing the date after a restart is caught again.
        let restarted = resolve(lock, now(start + 2 * hour, 10, "b"))!
        precondition(resolve(restarted, now(start + 50 * hour, 20, "b")) != nil)

        // Real storage. A lock saved by an older version has no anchor and stays on.
        let defaults = AppGroup.defaults
        defer { defaults.removePersistentDomain(forName: AppGroup.identifier) }
        defaults.removePersistentDomain(forName: AppGroup.identifier)
        let until = Date().timeIntervalSince1970 + 20 * hour
        defaults.set(until, forKey: SharedStoreKey.strictModeUntil)
        defaults.set(until - 24 * hour, forKey: SharedStoreKey.strictModeStartedAt)
        let upgraded = SharedStore.snapshot()
        precondition(upgraded.isStrictModeActive && upgraded.strictModeUntil!.timeIntervalSince1970 == until)
        precondition(!upgraded.canCancelStrictMode())

        // The same phone, but its date is now a day ahead of everything saved.
        var anchor = defaults.dictionary(forKey: SharedStoreKey.strictModeAnchor)!
        for key in ["until", "wall"] { anchor[key] = (anchor[key] as! Double) - 24 * hour }
        defaults.set(anchor, forKey: SharedStoreKey.strictModeAnchor)
        defaults.set(until - 24 * hour, forKey: SharedStoreKey.strictModeUntil)
        defaults.set(until - 48 * hour, forKey: SharedStoreKey.strictModeStartedAt)
        let moved = SharedStore.snapshot()
        precondition(moved.isStrictModeActive, "Changing the date must not end Strict mode")
        precondition(abs(moved.strictModeUntil!.timeIntervalSince1970 - until) < 5 && !moved.canCancelStrictMode())
        do { _ = try SharedStore.setStrictMode(false); preconditionFailure("Still locked") }
        catch SharedStoreError.strictModeActive {}
        // Restarted with the date set back to the start: no second minute to cancel.
        _ = moved
        defaults.removePersistentDomain(forName: AppGroup.identifier)
        let fresh = try SharedStore.setStrictMode(true)
        precondition(fresh.canCancelStrictMode() && SharedStore.snapshot().canCancelStrictMode())
        var other = defaults.dictionary(forKey: SharedStoreKey.strictModeAnchor)!
        // An extension that can't read the boot identity is still the same boot.
        other["boot"] = nil
        defaults.set(other, forKey: SharedStoreKey.strictModeAnchor)
        precondition(SharedStore.snapshot().canCancelStrictMode())
        other["boot"] = "another"
        defaults.set(other, forKey: SharedStoreKey.strictModeAnchor)
        let again = SharedStore.snapshot()
        precondition(again.isStrictModeActive && !again.canCancelStrictMode() && !SharedStore.snapshot().canCancelStrictMode())
        print("PASS: Strict mode keeps its 24 hours when the date is changed, across restarts and updates")
    }
}
