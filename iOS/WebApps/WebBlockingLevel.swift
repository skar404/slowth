import Foundation

/// A site's blocking as one step on a scale instead of a list of toggles.
/// Each level is a set of the existing site flags (`SiteFeature` raw values), and
/// harder levels contain the softer ones, so moving up never turns a flag off.
/// Nothing new is stored: the level is read back from the flags.
enum WebBlockingLevel: String, CaseIterable, Identifiable {
    case gentle, firm, hard, blocked
    var id: Self { self }

    /// Flags each step adds on a site: Gentle, then Firm, then Hard.
    private static func steps(site: String) -> [[String]] {
        switch site {
        case "youtube": return [["shorts"], ["hideHomeFeed", "autoplayOff"], ["hideRelated", "feed"]]
        case "instagram": return [["shorts"], ["feed"], ["stories", "following", "hideSuggestions"]]
        case "facebook": return [["shorts"], ["feed"], ["facebookFeeds"]]
        case "x": return [["shorts"], ["following"], ["hideSuggestions"]]
        case "tiktok": return [["following", "hideUpsells"], ["feed"]]
        case "threads": return [["following"]]
        case "reddit": return [["hidePromoted"], ["hideRecommendations"], ["following"]]
        case "linkedin": return [["hidePromoted"], ["hideNews"], ["networkFeed"]]
        default: return []
        }
    }

    /// Flags a level turns on. Blocked is the whole-site flag: it takes priority over the rest.
    static func flags(_ level: Self, site: String) -> Set<String> {
        if level == .blocked { return ["all"] }
        let count = level == .gentle ? 1 : level == .firm ? 2 : 3
        return Set(steps(site: site).prefix(count).joined())
    }

    /// Levels that differ on this site (Threads has only Gentle and Blocked).
    static func levels(for site: String) -> [Self] {
        var seen: [Set<String>] = []
        return allCases.filter { level in
            let flags = flags(level, site: site)
            guard !flags.isEmpty, !seen.contains(flags) else { return false }
            seen.append(flags)
            return true
        }
    }

    /// Display preferences rather than restrictions: kept as they are and ignored when matching.
    static let neutralFlags: Set<String> = ["oldReddit"]

    enum Match: Equatable {
        case off, level(WebBlockingLevel), custom
    }

    static func match(enabled: Set<String>, site: String) -> Match {
        if enabled.contains("all") { return .level(.blocked) }
        let restrictive = enabled.subtracting(neutralFlags)
        if restrictive.isEmpty { return .off }
        for level in levels(for: site) where flags(level, site: site) == restrictive { return .level(level) }
        return .custom
    }

    struct Change: Equatable {
        let flag: String
        let on: Bool
    }

    /// Flag changes that move a site to `target` (nil is Off). Flags are turned on
    /// before any is turned off, so the site is never briefly unprotected in between.
    static func changes(from enabled: Set<String>, to target: Self?, site: String, available: [String]) -> [Change] {
        let restrictive = available.filter { !neutralFlags.contains($0) }
        let wanted: Set<String>
        switch target {
        case .blocked?: wanted = enabled.union(["all"]) // the other flags stay set under the block
        case let level?: wanted = flags(level, site: site)
        case nil: wanted = []
        }
        let on = restrictive.filter { wanted.contains($0) && !enabled.contains($0) }.map { Change(flag: $0, on: true) }
        let off = restrictive.filter { !wanted.contains($0) && enabled.contains($0) }.map { Change(flag: $0, on: false) }
        return on + off
    }

    /// A change that turns anything off weakens the site: it needs the pause, and Strict mode refuses it.
    static func weakens(_ changes: [Change]) -> Bool { changes.contains { !$0.on } }
}
