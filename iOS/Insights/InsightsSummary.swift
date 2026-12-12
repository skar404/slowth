#if os(iOS) || PAUSE_TESTS
import Foundation

enum InsightsPeriod: String, CaseIterable, Identifiable {
    case day, week, month, sixtyDays
    var id: String { rawValue }

    /// Number of calendar days the period covers, ending today.
    var dayCount: Int {
        switch self {
        case .day: return 1
        case .week: return 7
        case .month: return 30
        case .sixtyDays: return 60
        }
    }
}

/// Pure aggregation over the counters; no UI or Screen Time types.
struct InsightsSummary: Equatable {
    struct Site: Equatable {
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

    static func dayKeys(endingAt end: Date, count: Int, calendar: Calendar = .current) -> Set<String> {
        Set((0..<max(0, count)).compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: end).map { InsightsDay.key($0, calendar: calendar) }
        })
    }
}
#endif
