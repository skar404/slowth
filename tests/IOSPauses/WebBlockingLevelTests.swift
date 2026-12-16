import Foundation

func check(_ condition: Bool, _ message: String, line: Int = #line) {
    if !condition { fatalError("WebBlockingLevelTests:\(line): \(message)") }
}

@main enum WebBlockingLevelChecks {
    static func main() {
        let sites = ["youtube", "instagram", "tiktok", "facebook", "x", "threads", "reddit", "linkedin"]
        let available: [String: [String]] = [
            "instagram": ["shorts", "feed", "stories", "following", "hideSuggestions", "all"],
            "youtube": ["shorts", "hideHomeFeed", "feed", "autoplayOff", "hideRelated", "all"],
            "facebook": ["shorts", "feed", "facebookFeeds", "all"],
            "x": ["shorts", "following", "hideSuggestions", "all"],
            "tiktok": ["feed", "following", "hideUpsells", "all"],
            "threads": ["following", "all"],
            "reddit": ["following", "hidePromoted", "hideRecommendations", "oldReddit", "all"],
            "linkedin": ["networkFeed", "hidePromoted", "hideNews", "all"],
        ]

        // ⚠️ Mirrors SiteBlockingSettings.defaultFlags (Shared/SharedStore.swift).
        let defaults: [String: Set<String>] = [
            "youtube": ["shorts", "autoplayOff"], "instagram": ["shorts", "feed"], "facebook": ["shorts", "feed"], "x": ["shorts", "following"],
            "tiktok": ["all"], "threads": ["following"], "reddit": ["hidePromoted", "hideRecommendations"],
            "linkedin": ["hidePromoted", "hideNews"],
        ]

        for site in sites {
            let levels = WebBlockingLevel.levels(for: site)
            check(levels.first == .standard && levels.last == .blackout, "\(site) runs Standard…Blackout")
            // Modes only use flags the site has, and Strict contains Standard.
            var previous: Set<String> = []
            for level in levels where level != .blackout {
                let flags = WebBlockingLevel.flags(level, site: site)
                check(flags.isSubset(of: Set(available[site]!)), "\(site) \(level) uses unknown flags")
                check(previous.isSubset(of: flags) && previous != flags, "\(site) \(level) is not harder")
                previous = flags
                check(WebBlockingLevel.match(enabled: flags, site: site) == .level(level), "\(site) \(level) round-trips")
                for softer in levels.prefix(while: { $0 != level }) {
                    let changes = WebBlockingLevel.changes(from: WebBlockingLevel.flags(softer, site: site), to: level,
                                                           site: site, available: available[site]!)
                    check(!WebBlockingLevel.weakens(changes), "\(site) \(softer)→\(level) weakens")
                }
            }
            // Every site starts on Standard; TikTok starts on Blackout.
            let expected: WebBlockingLevel = site == "tiktok" ? .blackout : .standard
            check(WebBlockingLevel.match(enabled: defaults[site]!, site: site) == .level(expected), "\(site) default")
        }
        check(WebBlockingLevel.levels(for: "threads") == [.standard, .blackout], "Threads has two modes")
        check(WebBlockingLevel.flags(.standard, site: "instagram") == ["shorts", "feed"], "Instagram Standard limits the feed")
        check(WebBlockingLevel.flags(.strict, site: "instagram") == ["shorts", "feed", "stories", "following", "hideSuggestions"],
              "Instagram Strict also hides Stories")

        // Old Reddit is a preference: it survives mode changes and does not make a mode Custom.
        check(WebBlockingLevel.match(enabled: ["hidePromoted", "hideRecommendations", "oldReddit"], site: "reddit") == .level(.standard),
              "neutral ignored")
        check(WebBlockingLevel.match(enabled: ["oldReddit"], site: "reddit") == .off, "neutral alone is Off")
        let reddit = WebBlockingLevel.changes(from: ["hidePromoted", "oldReddit"], to: nil, site: "reddit", available: available["reddit"]!)
        check(reddit == [.init(flag: "hidePromoted", on: false)], "Off keeps old Reddit")

        check(WebBlockingLevel.match(enabled: ["shorts", "stories"], site: "instagram") == .custom, "Custom")
        check(WebBlockingLevel.match(enabled: ["shorts", "feed"], site: "instagram") == .level(.standard), "Old Instagram default is Standard")
        check(WebBlockingLevel.match(enabled: [], site: "instagram") == .off, "Off")

        // Leaving Blackout turns flags on first, then off; Blackout keeps the other flags under it.
        let down = WebBlockingLevel.changes(from: ["all"], to: .standard, site: "youtube", available: available["youtube"]!)
        check(down == [.init(flag: "shorts", on: true), .init(flag: "autoplayOff", on: true), .init(flag: "all", on: false)],
              "on before off: \(down)")
        check(WebBlockingLevel.weakens(down), "Blackout→Standard weakens")
        let up = WebBlockingLevel.changes(from: ["shorts", "feed"], to: .blackout, site: "instagram", available: available["instagram"]!)
        check(up == [.init(flag: "all", on: true)], "Blackout only adds the whole-site flag")

        print("WebBlockingLevelTests passed")

        // One mode for every site.
        let standard = Dictionary(uniqueKeysWithValues: sites.map { ($0, WebBlockingLevel.flags(.standard, site: $0)) })
        check(WebBlockingLevel.closest(.strict, on: "threads") == .standard, "Threads has only Standard")
        check(WebBlockingLevel.closest(.strict, on: "youtube") == .strict, "YouTube has Strict")
        let matches = standard.mapValues { _ in WebBlockingLevel.Match.off }
        check(WebBlockingLevel.sharedLevel(matches) == nil, "Nothing follows when every site is off")
        for level in WebBlockingLevel.sharedLevels {
            let changes = WebBlockingLevel.sharedChanges(to: level, enabled: standard, available: available)
            var after = standard
            for (site, list) in changes {
                for change in list { if change.on { after[site]!.insert(change.flag) } else { after[site]!.remove(change.flag) } }
                check(!WebBlockingLevel.weakens(list), "Moving up from Standard never weakens \(site)")
            }
            let now = Dictionary(uniqueKeysWithValues: after.map { ($0, WebBlockingLevel.match(enabled: $1, site: $0)) })
            check(WebBlockingLevel.sharedLevel(now) == level, "All sites read back as \(level)")
        }
        var mixed = standard
        mixed["tiktok"] = ["all"]
        mixed["reddit"] = ["following"] // custom
        mixed["x"] = []
        let strict = WebBlockingLevel.sharedChanges(to: .strict, enabled: mixed, available: available)
        check(strict["tiktok"] == nil && strict["reddit"] == nil && strict["x"] == nil, "Blackout, Custom and Off keep their settings")
        check(strict["youtube"] != nil, "Scale sites move")
        print("PASS: one level for every site")
    }
}
