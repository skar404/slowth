import Foundation

func check(_ condition: Bool, _ message: String, line: Int = #line) {
    if !condition { fatalError("SofteningWaitTests:\(line): \(message)") }
}

@main enum SofteningWaitChecks {
    static func main() {
        let defaults = UserDefaults(suiteName: "SofteningWaitTests")!
        defaults.removePersistentDomain(forName: "SofteningWaitTests")
        let start = Date(timeIntervalSince1970: 1_000_000)

        check(SofteningWait.seconds == 3, "The wait is 3 s")
        check(!SofteningWait.isWaived(now: start, defaults: defaults), "The first change waits")
        check(SofteningWait.remaining(since: start, now: start.addingTimeInterval(1), waived: false) == 2, "Counts down")
        check(SofteningWait.remaining(since: start, now: start, waived: true) == 0, "A waived wait is over")

        SofteningWait.didWait(now: start, defaults: defaults)
        check(SofteningWait.isWaived(now: start.addingTimeInterval(29), defaults: defaults), "Changes in the next 30 s don't wait")
        // Confirming again inside the window doesn't extend it.
        SofteningWait.didWait(now: start.addingTimeInterval(20), defaults: defaults)
        check(!SofteningWait.isWaived(now: start.addingTimeInterval(31), defaults: defaults), "The wait returns 30 s after the first one")

        SofteningWait.didWait(now: start.addingTimeInterval(40), defaults: defaults)
        check(!SofteningWait.isWaived(now: start.addingTimeInterval(-3600), defaults: defaults), "A clock moved back doesn't keep the window open")
        print("SofteningWaitTests passed")
    }
}
