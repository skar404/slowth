import Foundation

enum AppGroup {
    static let identifier = "slowth.insights.tests." + UUID().uuidString
    static let defaults = UserDefaults(suiteName: identifier)!
}

@main enum InsightsChecks {
    static func main() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        Insights.testDirectory = folder

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        func date(_ day: Int) -> Date { Date(timeIntervalSince1970: 1_767_225_600 + Double(day) * 86_400 + 3600) }

        precondition(InsightsKey.siteSnapshot == InsightsSiteSnapshot.defaultsKey)

        // Metric allow-list: page-adjacent input must not grow the ledger.
        precondition(InsightsMetric.isValid("stop.youtube"))
        precondition(InsightsMetric.isValid("web.tiktok.blocked"))
        precondition(InsightsMetric.isValid("webapp.youtube.seconds"))
        precondition(!InsightsMetric.isValid("web.example.blocked"))
        precondition(!InsightsMetric.isValid("web.youtube.views"))
        precondition(!InsightsMetric.isValid("stop.youtube.extra"))
        precondition(!InsightsMetric.isValid("webapp.You Tube.seconds"))
        precondition(!InsightsMetric.isValid("leaves"))

        // Nothing is written while Insights is off.
        Insights.record(InsightsMetric.rest)
        Insights.waitForPendingWrites()
        precondition(Insights.ledger().days.isEmpty)

        Insights.enable(now: date(0))
        precondition(Insights.isEnabled && Insights.startedAt == date(0) && Insights.offerHandled)
        Insights.record(InsightsMetric.rest, at: date(0))
        Insights.record([InsightsMetric.stopped("youtube"): 2, "bogus": 5], at: date(0))
        Insights.waitForPendingWrites()
        var ledger = Insights.ledger()
        precondition(ledger.total(InsightsMetric.rest, days: [InsightsDay.key(date(0))]) == 1)
        precondition(ledger.total(InsightsMetric.stopped("youtube"), days: [InsightsDay.key(date(0))]) == 2)
        precondition(ledger.days.values.allSatisfy { $0["bogus"] == nil })

        // Counts never go negative and empty buckets disappear.
        var local = InsightsLedger()
        local.add(InsightsMetric.pause, count: 1, day: "2026-01-01")
        local.add(InsightsMetric.pause, count: -3, day: "2026-01-01")
        precondition(local.days.isEmpty)
        local.add(InsightsMetric.pause, count: 10_000_000, day: "2026-01-01")
        precondition(local.days["2026-01-01"]?[InsightsMetric.pause] == InsightsLedger.maxPerCall)

        // Retention keeps 120 days.
        var old = InsightsLedger()
        old.add(InsightsMetric.rest, count: 1, day: InsightsDay.key(date(0), calendar: calendar))
        old.add(InsightsMetric.rest, count: 1, day: InsightsDay.key(date(10), calendar: calendar))
        old.prune(now: date(129), calendar: calendar)
        precondition(old.days.count == 1)

        // Concurrent writers never lose increments.
        let first = date(0)
        DispatchQueue.concurrentPerform(iterations: 40) { _ in Insights.record(InsightsMetric.pause, at: first) }
        Insights.waitForPendingWrites()
        ledger = Insights.ledger()
        precondition(ledger.total(InsightsMetric.pause, days: [InsightsDay.key(date(0))]) == 40)

        // Summary: period windows, offered pauses, first-week baseline.
        var history = InsightsLedger()
        for day in 0..<21 {
            let key = InsightsDay.key(date(day), calendar: calendar)
            history.add(InsightsMetric.stopped("youtube"), count: day < 7 ? 10 : 4, day: key)
            history.add(InsightsMetric.pause, count: 1, day: key)
            history.add(InsightsMetric.web("youtube", .feedHidden), count: 2, day: key)
            history.add(InsightsMetric.webAppSeconds("youtube"), count: 60, day: key)
        }
        let week = InsightsSummary(ledger: history, startedAt: date(0), now: date(20), period: .week, calendar: calendar)
        precondition(week.daysSinceStart == 21)
        precondition(week.stopped == 28 && week.stoppedByApp["youtube"] == 28)
        precondition(week.pausesUsed == 7 && week.pausesOffered == 21)
        precondition(week.feedsHidden == 14)
        precondition(week.sites["youtube"]?.webAppSeconds == 420)
        precondition(abs((week.weeklyStopChange ?? 0) - (-0.6)) < 0.0001)
        let early = InsightsSummary(ledger: history, startedAt: date(0), now: date(2), period: .sixtyDays, calendar: calendar)
        precondition(early.isCollectingFirstWeek && early.weeklyStopChange == nil)
        precondition(early.pausesOffered == 9 && early.stopped == 30)
        let day = InsightsSummary(ledger: history, startedAt: date(0), now: date(20), period: .day, calendar: calendar)
        precondition(day.stopped == 4 && day.pausesOffered == 3)

        // Erase clears counts and restarts the baseline, but only Insights data.
        Insights.erase(now: date(5))
        precondition(Insights.ledger().days.isEmpty && Insights.startedAt == date(5))
        Insights.disable(erasingData: true)
        precondition(!Insights.isEnabled && Insights.startedAt == nil)
        Insights.record(InsightsMetric.rest, at: date(5))
        Insights.waitForPendingWrites()
        precondition(Insights.ledger().days.isEmpty)
        print("Insights checks passed")
    }
}
