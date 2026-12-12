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
    /// Total screen time and the selected-apps chart.
    case top
    /// By app and By site rows.
    case lists
    /// One line for the Apps tab card.
    case badge

    static func contextName(_ kind: InsightsReportKind, _ period: InsightsPeriod) -> String {
        "insights.\(kind.rawValue).\(period.rawValue)"
    }
}

/// Tracked apps and sites, identified inside the report extension only.
enum InsightsTracked {
    struct App { let id: String; let bundleIDs: Set<String> }
    static let apps: [App] = [
        App(id: "youtube", bundleIDs: ["com.google.ios.youtube"]),
        App(id: "instagram", bundleIDs: ["com.burbn.instagram"]),
    ]
    static let sites: [(id: String, domain: String)] = [
        ("youtube", "youtube.com"), ("instagram", "instagram.com"), ("x", "x.com"), ("tiktok", "tiktok.com"),
    ]
    static func site(forDomain domain: String) -> String? {
        let host = domain.lowercased()
        if host == "twitter.com" || host.hasSuffix(".twitter.com") { return "x" }
        return sites.first { host == $0.domain || host.hasSuffix("." + $0.domain) }?.id
    }
}

/// Slowth's own per-site counters for the selected period, written by the host
/// to the App Group before showing a report so the extension can draw the
/// By site rows next to Safari time. Contains counts only, never URLs.
struct InsightsSiteSnapshot: Codable, Equatable {
    /// Same value as `InsightsKey.siteSnapshot` (checked by InsightsTests).
    static let defaultsKey = "insights.siteSnapshot"
    struct Counts: Codable, Equatable {
        var shortsHidden = 0
        var feedHidden = 0
        var redirects = 0
        var blockedAttempts = 0
        var webAppSeconds = 0
    }
    var period: String
    var sites: [String: Counts]
}
#endif
