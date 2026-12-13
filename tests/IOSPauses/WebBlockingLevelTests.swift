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

        for site in sites {
            let levels = WebBlockingLevel.levels(for: site)
            check(levels.last == .blocked, "\(site) ends with Blocked")
            // Levels only use flags the site has, and each contains the softer one.
            var previous: Set<String> = []
            for level in levels where level != .blocked {
                let flags = WebBlockingLevel.flags(level, site: site)
                check(flags.isSubset(of: Set(available[site]!)), "\(site) \(level) uses unknown flags")
                check(previous.isSubset(of: flags) && previous != flags, "\(site) \(level) is not harder")
                previous = flags
                check(WebBlockingLevel.match(enabled: flags, site: site) == .level(level), "\(site) \(level) round-trips")
                // Moving up from a softer level never turns anything off.
                for softer in levels.prefix(while: { $0 != level }) {
                    let changes = WebBlockingLevel.changes(from: WebBlockingLevel.flags(softer, site: site), to: level,
                                                           site: site, available: available[site]!)
                    check(!WebBlockingLevel.weakens(changes), "\(site) \(softer)→\(level) weakens")
                }
            }
        }

        // Shipped defaults read as a level, not Custom.
        check(WebBlockingLevel.match(enabled: ["shorts"], site: "youtube") == .level(.gentle), "YouTube default")
        check(WebBlockingLevel.match(enabled: ["shorts", "feed"], site: "instagram") == .level(.firm), "Instagram default")
        check(WebBlockingLevel.match(enabled: ["shorts", "feed"], site: "facebook") == .level(.firm), "Facebook default")
        check(WebBlockingLevel.match(enabled: ["all"], site: "tiktok") == .level(.blocked), "TikTok default")
        check(WebBlockingLevel.match(enabled: ["following"], site: "threads") == .level(.gentle), "Threads default")
        check(WebBlockingLevel.levels(for: "threads") == [.gentle, .blocked], "Threads has two levels")

        // Old Reddit is a preference: it survives level changes and does not make a level Custom.
        check(WebBlockingLevel.match(enabled: ["hidePromoted", "oldReddit"], site: "reddit") == .level(.gentle), "neutral ignored")
        check(WebBlockingLevel.match(enabled: ["oldReddit"], site: "reddit") == .off, "neutral alone is Off")
        let reddit = WebBlockingLevel.changes(from: ["hidePromoted", "oldReddit"], to: nil, site: "reddit", available: available["reddit"]!)
        check(reddit == [.init(flag: "hidePromoted", on: false)], "Off keeps old Reddit")

        check(WebBlockingLevel.match(enabled: ["shorts", "stories"], site: "instagram") == .custom, "Custom")
        check(WebBlockingLevel.match(enabled: [], site: "instagram") == .off, "Off")

        // Leaving Blocked turns flags on first, then off; Blocked keeps the other flags under it.
        let down = WebBlockingLevel.changes(from: ["all"], to: .gentle, site: "youtube", available: available["youtube"]!)
        check(down == [.init(flag: "shorts", on: true), .init(flag: "all", on: false)], "on before off: \(down)")
        check(WebBlockingLevel.weakens(down), "Blocked→Gentle weakens")
        let up = WebBlockingLevel.changes(from: ["shorts", "feed"], to: .blocked, site: "instagram", available: available["instagram"]!)
        check(up == [.init(flag: "all", on: true)], "Blocked only adds the whole-site flag")

        print("WebBlockingLevelTests passed")
    }
}
