#if os(iOS) || PAUSE_TESTS
import Foundation

// Compiled into the host app and the Insights report extension.

enum InsightsPeriod: String, CaseIterable, Identifiable {
    case day, week, month, sixtyDays
    var id: String { rawValue }

    /// Number of calendar days the counters cover, ending today.
    var dayCount: Int {
        switch self {
        case .day: return 1
        case .week: return 7
        case .month: return 30
        case .sixtyDays: return 60
        }
    }
}

enum InsightsReportKind: String, CaseIterable {
    /// The whole Insights screen, drawn by the report extension so it can size
    /// itself to the selected apps and the sites actually used.
    case screen
    /// Only the screen-time chart, for the Insights section at the top of Settings.
    case chart

    static func contextName(_ kind: InsightsReportKind, _ period: InsightsPeriod) -> String {
        "insights.\(kind.rawValue).\(period.rawValue)"
    }
}

/// Supported sites, identified by domain inside the report extension only.
enum InsightsTracked {
    static let sites: [(id: String, domain: String)] = [
        ("youtube", "youtube.com"), ("instagram", "instagram.com"), ("facebook", "facebook.com"),
        ("x", "x.com"), ("tiktok", "tiktok.com"),
    ]
    static func site(forDomain domain: String) -> String? {
        let host = domain.lowercased()
        if host == "twitter.com" || host.hasSuffix(".twitter.com") { return "x" }
        return sites.first { host == $0.domain || host.hasSuffix("." + $0.domain) }?.id
    }
}

/// Written by the host to the App Group right before it shows the report:
/// Slowth's own counters for the period and the apps the user selected.
/// Counts and opaque app tokens only, never URLs or Screen Time data.
struct InsightsSiteSnapshot: Codable, Equatable {
    /// Same value as `InsightsKey.siteSnapshot` (checked by InsightsTests).
    static let defaultsKey = "insights.siteSnapshot"

    struct Counts: Codable, Equatable {
        var shortsHidden = 0
        var feedHidden = 0
        var redirects = 0
        var blockedAttempts = 0
        var webAppSeconds = 0
        var isEmpty: Bool { shortsHidden + feedHidden + redirects + blockedAttempts + webAppSeconds == 0 }
    }
    var period: String
    var sites: [String: Counts]
    var daysSinceStart = 1
    var startedAt: Date?
    var stopped = 0
    var rests = 0
    var feedsHidden = 0
    var pausesUsed = 0
    var pausesOffered = 0
    /// JSON-encoded `[ApplicationToken]`, in the order the app shows them.
    var appTokens: Data?
    /// Seconds in Slowth web apps per day (`dayKey`), last two weeks. Screen Time
    /// counts them as Slowth itself, so the chart moves them to the tracked-sites part.
    var webAppSecondsByDay: [String: Int]?

    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    var hasCounts: Bool { stopped + rests + feedsHidden + pausesUsed > 0 || sites.values.contains { !$0.isEmpty } }
}
#endif
