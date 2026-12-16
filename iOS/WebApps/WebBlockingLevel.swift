import Foundation

/// A site's blocking as one mode instead of a list of toggles: Standard, Strict,
/// Blackout, plus Custom for anything else (Off is only reachable through Custom).
/// Each mode is a set of the existing site flags (`SiteFeature` raw values), and
/// Strict contains Standard, so moving up never turns a flag off.
/// Nothing new is stored: the mode is read back from the flags.
enum WebBlockingLevel: String, CaseIterable, Identifiable {
    case standard, strict, blackout
    var id: Self { self }

    /// Flags each step adds on a site: Standard, then Strict.
    /// ⚠️ Standard is also the default (`SiteBlockingSettings.defaults`, `WebExt/config.js`), TikTok aside.
    private static func steps(site: String) -> [[String]] {
        switch site {
        case "youtube": return [["shorts", "autoplayOff"], ["hideHomeFeed", "hideRelated", "feed"]]
        case "instagram": return [["shorts", "feed"], ["stories", "following", "hideSuggestions"]]
        case "facebook": return [["shorts", "feed"], ["facebookFeeds"]]
        case "x": return [["shorts", "following"], ["hideSuggestions"]]
        case "tiktok": return [["following", "hideUpsells"], ["feed"]]
        case "threads": return [["following"]]
        case "reddit": return [["hidePromoted", "hideRecommendations"], ["following"]]
        case "linkedin": return [["hidePromoted", "hideNews"], ["networkFeed"]]
        default: return []
        }
    }

    /// Flags a mode turns on. Blackout is the whole-site flag: it takes priority over the rest.
    static func flags(_ level: Self, site: String) -> Set<String> {
        if level == .blackout { return ["all"] }
        return Set(steps(site: site).prefix(level == .standard ? 1 : 2).joined())
    }

    /// Modes that differ on this site (Threads has only Standard and Blackout).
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
        if enabled.contains("all") { return .level(.blackout) }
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
        case .blackout?: wanted = enabled.union(["all"]) // the other flags stay set under the block
        case let level?: wanted = flags(level, site: site)
        case nil: wanted = []
        }
        let on = restrictive.filter { wanted.contains($0) && !enabled.contains($0) }.map { Change(flag: $0, on: true) }
        let off = restrictive.filter { !wanted.contains($0) && enabled.contains($0) }.map { Change(flag: $0, on: false) }
        return on + off
    }

    // MARK: One level for every site

    /// Modes offered for all sites at once. Blackout stays a per-site choice.
    static let sharedLevels: [Self] = [.standard, .strict]

    /// What `level` means on a site that has fewer steps: its hardest level at or below it.
    static func closest(_ level: Self, on site: String) -> Self? {
        let own = levels(for: site).filter { $0 != .blackout }
        return own.last { $0.rank <= level.rank } ?? own.first
    }

    /// An all-sites choice moves sites between Standard and Strict. Off, Blackout and
    /// Custom were set on purpose, so they keep their settings.
    static func followsSharedLevel(_ match: Match) -> Bool {
        if case .level(let level) = match { return level != .blackout }
        return false
    }

    /// The shared level the sites are on now, or nil when they differ.
    static func sharedLevel(_ matches: [String: Match]) -> Self? {
        let following = matches.filter { followsSharedLevel($0.value) }
        guard !following.isEmpty else { return nil }
        return sharedLevels.last { level in
            following.allSatisfy { site, match in match == .level(closest(level, on: site) ?? level) }
        }
    }

    /// Per-site changes for one level on every following site.
    static func sharedChanges(to level: Self, enabled: [String: Set<String>],
                              available: [String: [String]]) -> [String: [Change]] {
        var result: [String: [Change]] = [:]
        for (site, flags) in enabled where followsSharedLevel(match(enabled: flags, site: site)) {
            guard let target = closest(level, on: site) else { continue }
            let changes = changes(from: flags, to: target, site: site, available: available[site] ?? [])
            if !changes.isEmpty { result[site] = changes }
        }
        return result
    }

    var rank: Int { Self.allCases.firstIndex(of: self)! + 1 }

    /// A change that turns anything off weakens the site: it needs the pause, and Strict mode refuses it.
    static func weakens(_ changes: [Change]) -> Bool { changes.contains { !$0.on } }
}
