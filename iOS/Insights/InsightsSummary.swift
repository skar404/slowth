#if os(iOS) || PAUSE_TESTS
import Foundation

/// Pure aggregation over the counters; no UI or Screen Time types.
struct InsightsSummary: Hashable {
    struct Site: Hashable {
        var shortsHidden = 0
        var feedHidden = 0
        var redirects = 0
        var blockedAttempts = 0
        var webAppSeconds = 0
        var isEmpty: Bool { shortsHidden + feedHidden + redirects + blockedAttempts + webAppSeconds == 0 }
    }

    var stopped = 0
    var stoppedByApp: [String: Int] = [:]
    var rests = 0
    var feedsHidden = 0
    var pausesUsed = 0
    var pausesOffered = 0
    var sites: [String: Site] = [:]
    /// Days since Insights started, counting today as day 1.
    var daysSinceStart = 1
    /// Stops this week vs the first full week; nil until a week has been collected.
    var weeklyStopChange: Double?
    var isCollectingFirstWeek: Bool { daysSinceStart < 7 }
    var hasCounts: Bool { stopped + rests + feedsHidden + pausesUsed > 0 || !sites.isEmpty }

    static let pausesPerDay = 3
    /// Web-app services that count toward a mockup "site" row.
    static let webAppServiceSite: [String: String] = [
        "youtube": "youtube", "instagram": "instagram", "facebook": "facebook", "x": "x", "tiktok": "tiktok"
    ]

    init() {}

    init(ledger: InsightsLedger, startedAt: Date, now: Date, period: InsightsPeriod,
         calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        let start = min(calendar.startOfDay(for: startedAt), today)
        daysSinceStart = (calendar.dateComponents([.day], from: start, to: today).day ?? 0) + 1

        let periodDays = min(period.dayCount, daysSinceStart)
        let keys = Self.dayKeys(endingAt: today, count: periodDays, calendar: calendar)

        for app in InsightsMetric.stoppedApps {
            let value = ledger.total(InsightsMetric.stopped(app), days: keys)
            if value > 0 { stoppedByApp[app] = value }
            stopped += value
        }
        rests = ledger.total(InsightsMetric.rest, days: keys)
        pausesUsed = ledger.total(InsightsMetric.pause, days: keys)
        pausesOffered = periodDays * Self.pausesPerDay
        feedsHidden = ledger.total(where: { $0.hasPrefix("web.") && $0.hasSuffix(".feed") }, days: keys)

        for site in InsightsMetric.sites {
            var value = Site()
            value.shortsHidden = ledger.total(InsightsMetric.web(site, .shortsHidden), days: keys)
            value.feedHidden = ledger.total(InsightsMetric.web(site, .feedHidden), days: keys)
            value.redirects = ledger.total(InsightsMetric.web(site, .redirect), days: keys)
            value.blockedAttempts = ledger.total(InsightsMetric.web(site, .blockedAttempt), days: keys)
            for (service, mapped) in Self.webAppServiceSite where mapped == site {
                value.webAppSeconds += ledger.total(InsightsMetric.webAppSeconds(service), days: keys)
            }
            if !value.isEmpty { sites[site] = value }
        }

        if daysSinceStart >= 14 {
            let stopsMatch: (String) -> Bool = { $0.hasPrefix("stop.") }
            let firstWeek = Self.dayKeys(endingAt: calendar.date(byAdding: .day, value: 6, to: start) ?? start,
                                         count: 7, calendar: calendar)
            let thisWeek = Self.dayKeys(endingAt: today, count: 7, calendar: calendar)
            let base = ledger.total(where: stopsMatch, days: firstWeek)
            let current = ledger.total(where: stopsMatch, days: thisWeek)
            if base > 0 { weeklyStopChange = Double(current - base) / Double(base) }
        }
    }

    struct Day: Hashable, Identifiable {
        let date: Date
        let stopped: Int
        var id: Date { date }
    }

    /// Shorts & Reels stopped per day, oldest first, for the Settings chart.
    /// Days before Insights started count as zero.
    static func dailyStops(ledger: InsightsLedger, now: Date, days: Int = 7,
                           calendar: Calendar = .current) -> [Day] {
        let today = calendar.startOfDay(for: now)
        return (0..<max(0, days)).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let key: Set<String> = [InsightsDay.key(date, calendar: calendar)]
            return Day(date: date, stopped: ledger.total(where: { $0.hasPrefix("stop.") }, days: key))
        }
    }

    /// Seconds in Slowth web apps per day over the last `days` days, for the report's chart.
    static func dailyWebAppSeconds(ledger: InsightsLedger, now: Date, days: Int = 14,
                                   calendar: Calendar = .current) -> [String: Int] {
        let today = calendar.startOfDay(for: now)
        var result: [String: Int] = [:]
        for offset in 0..<max(0, days) {
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let key = InsightsDay.key(date, calendar: calendar)
            let seconds = ledger.total(where: { $0.hasPrefix("webapp.") && $0.hasSuffix(".seconds") }, days: [key])
            if seconds > 0 { result[key] = seconds }
        }
        return result
    }

    static func dayKeys(endingAt end: Date, count: Int, calendar: Calendar = .current) -> Set<String> {
        Set((0..<max(0, count)).compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: end).map { InsightsDay.key($0, calendar: calendar) }
        })
    }
}
#endif
