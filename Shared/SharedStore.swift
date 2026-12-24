import Foundation
#if os(iOS) && canImport(FamilyControls)
import FamilyControls

/// Shared by the host and extensions; do not put this policy on MainActor.
enum IOSProtectionAuthorization {
    static func approved(_ status: AuthorizationStatus) -> Bool {
        if status == .approved { return true }
        if #available(iOS 26.4, *), status == .approvedWithDataAccess { return true }
        return false
    }
}
#endif

// Keys are shared with WebExt/config.js. Legacy modes are read only during migration.
enum SiteFeature: String, CaseIterable {
    case shorts, feed, stories, hideHomeFeed, all
    case autoplayOff, hideRelated, following, hideSuggestions, facebookFeeds, hideUpsells, hidePromoted, hideRecommendations, oldReddit, networkFeed, hideNews

    static func available(for site: String) -> [SiteFeature] {
        switch site {
        case "instagram": return [.shorts, .feed, .stories, .following, .hideSuggestions, .all]
        case "youtube": return [.shorts, .hideHomeFeed, .feed, .autoplayOff, .hideRelated, .all]
        case "facebook": return [.shorts, .feed, .facebookFeeds, .all]
        case "x": return [.shorts, .following, .hideSuggestions, .all]
        case "tiktok": return [.feed, .following, .hideUpsells, .all]
        case "threads": return [.following, .all]
        case "reddit": return [.following, .hidePromoted, .hideRecommendations, .oldReddit, .all]
        case "linkedin": return [.networkFeed, .hidePromoted, .hideNews, .all]
        default: return []
        }
    }

    func label(for site: String) -> String {
        switch self {
        case .all: return AppLocalization.string("Block site")
        case .feed: return AppLocalization.string("Block Infinite Feed")
        case .stories: return AppLocalization.string("Stories")
        case .hideHomeFeed: return AppLocalization.string("Hide home feed")
        case .autoplayOff: return AppLocalization.string("Disable autoplay")
        case .hideRelated: return AppLocalization.string("Hide suggested videos")
        case .following: return AppLocalization.string("Open Following")
        case .hideSuggestions: return AppLocalization.string("Hide suggested accounts")
        case .facebookFeeds: return AppLocalization.string("Open Feeds")
        case .hideUpsells: return AppLocalization.string("Hide purchase and install offers")
        case .hidePromoted:
            let label = AppLocalization.string("Hide promoted posts")
            return site == "linkedin" ? label + " · " + AppLocalization.string("Hide recommendations") : label
        case .hideRecommendations: return AppLocalization.string("Hide recommendations")
        case .oldReddit: return AppLocalization.string("Use old Reddit")
        case .networkFeed: return AppLocalization.string("Open Network feed")
        case .hideNews: return AppLocalization.string("Hide news sidebar")
        case .shorts:
            switch site {
            case "youtube": return AppLocalization.string("Block Shorts")
            case "x": return AppLocalization.string("Block Explore & trends")
            default: return AppLocalization.string("Block Reels")
            }
        }
    }
}

// Form can flatten nested ForEach rows. Scope control identity to both the site
// and feature so repeated features (especially "all") never reuse another site's row.
struct SiteBlockingControl: Identifiable {
    let site: String
    let feature: SiteFeature

    var id: String { "safari.\(site).\(feature.rawValue)" }

    static func controls(for site: String) -> [Self] {
        let features = SiteFeature.available(for: site)
        return features.sorted { ($0 == .all ? 0 : 1) < ($1 == .all ? 0 : 1) }
            .map { Self(site: site, feature: $0) }
    }
}

struct SiteBlockingSettings: Codable, Equatable {
    private var flags: [String: Bool] = [:]

    init(shorts: Bool = false, feed: Bool = false, all: Bool = false, stories: Bool = false, hideHomeFeed: Bool = false) {
        self[.shorts] = shorts
        self[.feed] = feed
        self[.all] = all
        self[.stories] = stories
        self[.hideHomeFeed] = hideHomeFeed
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.singleValueContainer().decode([String: Bool].self)
        flags = values.filter { $0.value && SiteFeature(rawValue: $0.key) != nil }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(dictionary)
    }

    subscript(feature: SiteFeature) -> Bool {
        get { flags[feature.rawValue] == true }
        set { flags[feature.rawValue] = newValue ? true : nil }
    }

    var dictionary: [String: Bool] {
        Dictionary(uniqueKeysWithValues: SiteFeature.allCases.map { ($0.rawValue, self[$0]) })
    }

    var shorts: Bool { self[.shorts] }
    var feed: Bool { self[.feed] }
    var all: Bool { self[.all] }
    var stories: Bool { self[.stories] }
    var hideHomeFeed: Bool { self[.hideHomeFeed] }

    /// Every site starts on the Standard mode (`WebBlockingLevel`); TikTok starts blocked.
    /// ⚠️ Mirrors WebExt/config.js DEFAULT_TOGGLES — keep both in sync.
    static func defaults(for site: String) -> Self {
        Self(enabled: defaultFlags(for: site))
    }

    static func defaultFlags(for site: String) -> Set<String> {
        switch site {
        case "youtube": return ["shorts", "autoplayOff"]
        case "instagram", "facebook": return ["shorts", "feed"]
        case "x": return ["shorts", "following"]
        case "tiktok": return ["all"]
        case "threads": return ["following"]
        case "reddit": return ["hidePromoted", "hideRecommendations"]
        case "linkedin": return ["hidePromoted", "hideNews"]
        default: return []
        }
    }

    /// Defaults shipped up to 2026.12.2, before the Standard mode.
    static func previousDefaultFlags(for site: String) -> Set<String> {
        switch site {
        case "youtube", "x": return ["shorts"]
        case "instagram", "facebook": return ["shorts", "feed"]
        case "tiktok": return ["all"]
        case "threads": return ["following"]
        case "reddit", "linkedin": return ["hidePromoted"]
        default: return []
        }
    }

    init(enabled: Set<String>) {
        self.init()
        for raw in enabled { if let feature = SiteFeature(rawValue: raw) { self[feature] = true } }
    }

    var enabledFlags: Set<String> { Set(flags.filter(\.value).keys) }

    /// One-time move to Standard: a site still on the old defaults was never set up
    /// by the user, so it takes the new default. Anything the user changed is kept.
    static func movedToStandardDefaults(_ toggles: [String: Self]) -> [String: Self] {
        toggles.reduce(into: [:]) { result, entry in
            let (site, settings) = entry
            result[site] = settings.enabledFlags == previousDefaultFlags(for: site) ? defaults(for: site) : settings
        }
    }

    static func migrated(_ raw: Any?, site: String) -> Self {
        if let flags = raw as? [String: Bool] {
            var settings = defaults(for: site)
            for feature in SiteFeature.available(for: site) {
                if let value = flags[feature.rawValue] { settings[feature] = value }
            }
            return settings
        }
        let mode: String
        if let value = raw as? String { mode = value }
        else if let enabled = raw as? Bool { mode = enabled ? (site == "tiktok" ? "all" : "shorts") : "off" }
        else { return defaults(for: site) }
        switch mode {
        case "off": return Self()
        case "shorts": return Self(shorts: SiteFeature.available(for: site).contains(.shorts))
        case "feed": return Self(shorts: SiteFeature.available(for: site).contains(.shorts), feed: ["instagram", "facebook"].contains(site))
        case "all":
            var settings = defaults(for: site)
            settings[.all] = true
            return settings
        default: return defaults(for: site)
        }
    }
}

struct SharedState: Codable, Equatable {
    var toggles: [String: SiteBlockingSettings]
    var strictModeUntil: Date?
    var strictModeStartedAt: Date? = nil
    var rulesFetchedAt: Date?
    var onboardingDone: Bool
    var supportCardDismissed: Bool
    var realtimeShieldEnabled: Bool
    var realtimeYouTubeBlockingEnabled: Bool
    var softYouTubeBlockingEnabled: Bool
    var youtubeShieldRestoreDeferred: Bool
    var realtimeInstagramReelsBlockingEnabled: Bool
    var realtimeInstagramStoriesBlockingEnabled: Bool
    var youtubeSelectionData: Data?
    var realtimeFacebookReelsBlockingEnabled = false
    var realtimeXReelsBlockingEnabled = false
    var realtimeFacebookStoriesBlockingEnabled = false
    var facebookSelectionData: Data?
    var xSelectionData: Data?
    var lastFacebookReelsDetectionAt: Date?
    var lastXReelsDetectionAt: Date?
    var lastFacebookStoriesDetectionAt: Date?
    var instagramSelectionData: Data?
    var broadcastActive: Bool
    var lastYouTubeShortsDetectionAt: Date?
    var lastInstagramReelsDetectionAt: Date?
    var lastInstagramStoriesDetectionAt: Date?
    var lastInstagramShieldPresentedAt: Date?
    var lastShieldActionInvokedAt: Date?
    var realtimeShieldDiagnostics: RealtimeShieldDiagnostics

    static let supportedSites = ["youtube", "instagram", "tiktok", "facebook", "x", "threads", "reddit", "linkedin"]

    static var defaultState: SharedState {
        SharedState(
            toggles: Dictionary(uniqueKeysWithValues: supportedSites.map { ($0, SiteBlockingSettings.defaults(for: $0)) }),
            strictModeUntil: nil,
            rulesFetchedAt: nil,
            onboardingDone: false,
            supportCardDismissed: false,
            realtimeShieldEnabled: false,
            realtimeYouTubeBlockingEnabled: false,
            softYouTubeBlockingEnabled: false,
            youtubeShieldRestoreDeferred: false,
            realtimeInstagramReelsBlockingEnabled: false,
            realtimeInstagramStoriesBlockingEnabled: false,
            youtubeSelectionData: nil,
            instagramSelectionData: nil,
            broadcastActive: false,
            lastYouTubeShortsDetectionAt: nil,
            lastInstagramReelsDetectionAt: nil,
            lastInstagramStoriesDetectionAt: nil,
            lastInstagramShieldPresentedAt: nil,
            lastShieldActionInvokedAt: nil,
            realtimeShieldDiagnostics: .empty
        )
    }

    var isStrictModeActive: Bool {
        guard let until = strictModeUntil else { return false }
        return until > Date()
    }

    var strictModeCancellationUntil: Date? {
        strictModeStartedAt?.addingTimeInterval(60)
    }

    func canCancelStrictMode(at now: Date = Date()) -> Bool {
        guard let until = strictModeUntil, until > now,
              let start = strictModeStartedAt, start <= now,
              let deadline = strictModeCancellationUntil else { return false }
        return now < deadline
    }

    var realtimeInstagramBlockingEnabled: Bool {
        realtimeInstagramReelsBlockingEnabled || realtimeInstagramStoriesBlockingEnabled
    }

    var realtimeFacebookBlockingEnabled: Bool {
        realtimeFacebookReelsBlockingEnabled || realtimeFacebookStoriesBlockingEnabled
    }

    var realtimeXBlockingEnabled: Bool {
        realtimeXReelsBlockingEnabled
    }
}

struct RealtimeShieldDiagnostics: Codable, Equatable {
    var modelStatus: String
    var modelVersion: String?
    var receivedVideoFrames: Int
    var inferenceCount: Int
    var lastApp: String?
    var lastContent: String?
    var appProbabilities: [String: Double]?
    var contentProbabilities: [String: Double]?
    var jointProbabilities: [String: Double]?
    var confidenceThresholds: [String: Double]?
    var requiredConsecutiveHits: Int?
    var lastInferenceDurationMS: Double?
    var inferenceP95MS: Double?
    var youtubeShortsStreak: Int
    var instagramReelsStreak: Int
    var instagramStoriesStreak: Int
    var youtubeCandidateEvents: Int
    var instagramCandidateEvents: Int
    var instagramStoriesCandidateEvents: Int
    var youtubeShieldLatched: Bool
    var instagramShieldLatched: Bool
    var youtubeGraceRemainingSeconds: Double?
    var instagramGraceRemainingSeconds: Double?
    var lastClassifierError: String?
    var availableMemoryMB: Double?
    var currentFootprintMB: Double?
    var peakFootprintMB: Double?
    var updatedAt: Date?
    // Optional fields keep diagnostics written by older extensions decodable.
    var facebookReelsStreak: Int? = nil
    var xReelsStreak: Int? = nil
    var facebookStoriesStreak: Int? = nil
    var facebookCandidateEvents: Int? = nil
    var xCandidateEvents: Int? = nil
    var facebookStoriesCandidateEvents: Int? = nil
    var facebookShieldLatched: Bool? = nil
    var xShieldLatched: Bool? = nil
    var facebookGraceRemainingSeconds: Double? = nil
    var xGraceRemainingSeconds: Double? = nil

    static let empty = RealtimeShieldDiagnostics(
        modelStatus: "not started",
        modelVersion: nil,
        receivedVideoFrames: 0,
        inferenceCount: 0,
        lastApp: nil,
        lastContent: nil,
        appProbabilities: nil,
        contentProbabilities: nil,
        jointProbabilities: nil,
        confidenceThresholds: nil,
        requiredConsecutiveHits: nil,
        lastInferenceDurationMS: nil,
        inferenceP95MS: nil,
        youtubeShortsStreak: 0,
        instagramReelsStreak: 0,
        instagramStoriesStreak: 0,
        youtubeCandidateEvents: 0,
        instagramCandidateEvents: 0,
        instagramStoriesCandidateEvents: 0,
        youtubeShieldLatched: false,
        instagramShieldLatched: false,
        youtubeGraceRemainingSeconds: nil,
        instagramGraceRemainingSeconds: nil,
        lastClassifierError: nil,
        availableMemoryMB: nil,
        currentFootprintMB: nil,
        peakFootprintMB: nil,
        updatedAt: nil
    )
}

enum SharedStoreKey {
    static let toggles = "toggles" // Legacy modes, retained for migration.
    static let siteBlocking = "siteBlockingV2"
    static let standardDefaultsMigrated = "siteBlockingStandardDefaults"
    static let strictModeUntil = "strictModeUntil"
    static let strictModeStartedAt = "strictModeStartedAt"
    static let strictModeAnchor = "strictModeAnchor"
    static let rules = "rules"
    static let rulesEtag = "rulesEtag"
    static let rulesFetchedAt = "rulesFetchedAt"
    static let rulesLastAttemptAt = "rulesLastAttemptAt"
    static let onboardingDone = "onboardingDone"
    static let supportCardDismissed = "supportCardDismissed"
    static let realtimeShieldEnabled = "realtimeShieldEnabled"
    static let realtimeYouTubeBlockingEnabled = "realtimeYouTubeBlockingEnabled"
    static let softYouTubeBlockingEnabled = "softYouTubeBlockingEnabled"
    static let youtubeShieldRestoreDeferred = "youtubeShieldRestoreDeferred"
    static let softYouTubeMonitorGeneration = "softYouTubeMonitorGeneration"
    static let slowthAppForeground = "slowthAppForeground"
    static let realtimeInstagramReelsBlockingEnabled = "realtimeInstagramReelsBlockingEnabled"
    static let realtimeFacebookReelsBlockingEnabled = "realtimeFacebookReelsBlockingEnabled"
    static let realtimeXReelsBlockingEnabled = "realtimeXReelsBlockingEnabled"
    static let realtimeInstagramStoriesBlockingEnabled = "realtimeInstagramStoriesBlockingEnabled"
    static let realtimeFacebookStoriesBlockingEnabled = "realtimeFacebookStoriesBlockingEnabled"
    static let youtubeSelectionData = "youtubeSelectionData"
    static let instagramSelectionData = "instagramSelectionData"
    static let facebookSelectionData = "facebookSelectionData"
    static let xSelectionData = "xSelectionData"
    static let broadcastActive = "broadcastActive"
    static let lastYouTubeShortsDetectionAt = "lastYouTubeShortsDetectionAt"
    static let lastInstagramReelsDetectionAt = "lastInstagramReelsDetectionAt"
    static let lastFacebookReelsDetectionAt = "lastFacebookReelsDetectionAt"
    static let lastXReelsDetectionAt = "lastXReelsDetectionAt"
    static let lastInstagramStoriesDetectionAt = "lastInstagramStoriesDetectionAt"
    static let lastFacebookStoriesDetectionAt = "lastFacebookStoriesDetectionAt"
    static let lastInstagramShieldPresentedAt = "lastInstagramShieldPresentedAt"
    static let lastShieldActionInvokedAt = "lastShieldActionInvokedAt"
    static let realtimeRecordingPromptRequestedAt = "realtimeRecordingPromptRequestedAt"
    static let realtimeShieldDiagnostics = "realtimeShieldDiagnostics"
}

enum RealtimeShieldSurface: String {
    case youtube
    case instagram
    case facebook
    case x
}

enum SharedStoreError: Error {
    case strictModeActive
    case invalidValue
}

enum SharedStore {
    private static var d: UserDefaults { AppGroup.defaults }

    static func snapshot() -> SharedState {
        let strict = resolvedStrictModeUntil()
        let stored = d.dictionary(forKey: SharedStoreKey.siteBlocking)
        let legacy = d.dictionary(forKey: SharedStoreKey.toggles) ?? [:]
        var toggles = Dictionary(uniqueKeysWithValues: SharedState.supportedSites.map { site in
            (site, SiteBlockingSettings.migrated(stored?[site] ?? legacy[site], site: site))
        })
        // Representation-only migration is safe during Strict mode: effective blocking is unchanged.
        if stored == nil {
            d.set(toggles.mapValues { $0.dictionary }, forKey: SharedStoreKey.siteBlocking)
            // New installs and legacy modes already hold what the user chose.
            d.set(true, forKey: SharedStoreKey.standardDefaultsMigrated)
        } else if !d.bool(forKey: SharedStoreKey.standardDefaultsMigrated),
                  strict == nil {
            // Moving to Standard can turn a flag off, so it waits for Strict mode to end.
            toggles = SiteBlockingSettings.movedToStandardDefaults(toggles)
            d.set(toggles.mapValues { $0.dictionary }, forKey: SharedStoreKey.siteBlocking)
            d.set(true, forKey: SharedStoreKey.standardDefaultsMigrated)
        }

        let until = strict

        let fetchedAt: Date? = {
            let ts = d.double(forKey: SharedStoreKey.rulesFetchedAt)
            return ts > 0 ? Date(timeIntervalSince1970: ts) : nil
        }()

        let onboardingDone = d.bool(forKey: SharedStoreKey.onboardingDone)
        let supportCardDismissed = d.bool(forKey: SharedStoreKey.supportCardDismissed)
        let realtimeShieldEnabled = d.bool(forKey: SharedStoreKey.realtimeShieldEnabled)
        let hasValidYouTubeSelection = hasValidYouTubeSelection()
        let requestedYouTubeBlocking = d.bool(forKey: SharedStoreKey.realtimeYouTubeBlockingEnabled)
        let realtimeYouTubeBlockingEnabled = requestedYouTubeBlocking && hasValidYouTubeSelection
        let softYouTubeBlockingEnabled = d.bool(forKey: SharedStoreKey.softYouTubeBlockingEnabled)
        var youtubeShieldRestoreDeferred = d.bool(
            forKey: SharedStoreKey.youtubeShieldRestoreDeferred
        )
        if requestedYouTubeBlocking && !hasValidYouTubeSelection {
            // Normalize stale state left by an empty/cancelled picker result:
            // selecting an app later must not silently enable blocking.
            d.set(false, forKey: SharedStoreKey.realtimeYouTubeBlockingEnabled)
        }
        if youtubeShieldRestoreDeferred
            && (!realtimeShieldEnabled
                || !realtimeYouTubeBlockingEnabled
                || !softYouTubeBlockingEnabled) {
            // A deferral only makes sense while every part of soft YouTube
            // blocking is still enabled. Normalize stale cross-process state.
            youtubeShieldRestoreDeferred = false
            d.set(false, forKey: SharedStoreKey.youtubeShieldRestoreDeferred)
        }
        let hasValidInstagramSelection = hasValidInstagramSelection()
        let requestedInstagramReelsBlocking = d.bool(
            forKey: SharedStoreKey.realtimeInstagramReelsBlockingEnabled
        )
        let requestedInstagramStoriesBlocking = d.bool(
            forKey: SharedStoreKey.realtimeInstagramStoriesBlockingEnabled
        )
        let realtimeInstagramReelsBlockingEnabled = requestedInstagramReelsBlocking
            && hasValidInstagramSelection
        let realtimeInstagramStoriesBlockingEnabled = requestedInstagramStoriesBlocking
            && hasValidInstagramSelection
        if !hasValidInstagramSelection {
            if requestedInstagramReelsBlocking {
                d.set(false, forKey: SharedStoreKey.realtimeInstagramReelsBlockingEnabled)
            }
            if requestedInstagramStoriesBlocking {
                d.set(false, forKey: SharedStoreKey.realtimeInstagramStoriesBlockingEnabled)
            }
        }
        let hasValidFacebookSelection = hasValidFacebookSelection()
        let requestedFacebookReelsBlocking = d.bool(
            forKey: SharedStoreKey.realtimeFacebookReelsBlockingEnabled
        )
        let requestedFacebookStoriesBlocking = d.bool(
            forKey: SharedStoreKey.realtimeFacebookStoriesBlockingEnabled
        )
        let realtimeFacebookReelsBlockingEnabled = requestedFacebookReelsBlocking
            && hasValidFacebookSelection
        let realtimeFacebookStoriesBlockingEnabled = requestedFacebookStoriesBlocking
            && hasValidFacebookSelection
        if !hasValidFacebookSelection {
            if requestedFacebookReelsBlocking {
                d.set(false, forKey: SharedStoreKey.realtimeFacebookReelsBlockingEnabled)
            }
            if requestedFacebookStoriesBlocking {
                d.set(false, forKey: SharedStoreKey.realtimeFacebookStoriesBlockingEnabled)
            }
        }
        let hasValidXSelection = hasValidXSelection()
        let requestedXReelsBlocking = d.bool(forKey: SharedStoreKey.realtimeXReelsBlockingEnabled)
        let realtimeXReelsBlockingEnabled = requestedXReelsBlocking && hasValidXSelection
        if !hasValidXSelection { d.set(false, forKey: SharedStoreKey.realtimeXReelsBlockingEnabled) }

        let broadcastActive = RecordingLiveness.isActive(d)

        func date(forKey key: String) -> Date? {
            let ts = d.double(forKey: key)
            return ts > 0 ? Date(timeIntervalSince1970: ts) : nil
        }

        return SharedState(
            toggles: toggles,
            strictModeUntil: until,
            strictModeStartedAt: until == nil ? nil : date(forKey: SharedStoreKey.strictModeStartedAt),
            rulesFetchedAt: fetchedAt,
            onboardingDone: onboardingDone,
            supportCardDismissed: supportCardDismissed,
            realtimeShieldEnabled: realtimeShieldEnabled,
            realtimeYouTubeBlockingEnabled: realtimeYouTubeBlockingEnabled,
            softYouTubeBlockingEnabled: softYouTubeBlockingEnabled,
            youtubeShieldRestoreDeferred: youtubeShieldRestoreDeferred,
            realtimeInstagramReelsBlockingEnabled: realtimeInstagramReelsBlockingEnabled,
            realtimeInstagramStoriesBlockingEnabled: realtimeInstagramStoriesBlockingEnabled,
            youtubeSelectionData: d.data(forKey: SharedStoreKey.youtubeSelectionData),
            realtimeFacebookReelsBlockingEnabled: realtimeFacebookReelsBlockingEnabled,
            realtimeXReelsBlockingEnabled: realtimeXReelsBlockingEnabled,
            realtimeFacebookStoriesBlockingEnabled: realtimeFacebookStoriesBlockingEnabled,
            facebookSelectionData: d.data(forKey: SharedStoreKey.facebookSelectionData),
            xSelectionData: d.data(forKey: SharedStoreKey.xSelectionData),
            lastFacebookReelsDetectionAt: date(forKey: SharedStoreKey.lastFacebookReelsDetectionAt),
            lastXReelsDetectionAt: date(forKey: SharedStoreKey.lastXReelsDetectionAt),
            lastFacebookStoriesDetectionAt: date(forKey: SharedStoreKey.lastFacebookStoriesDetectionAt),
            instagramSelectionData: d.data(forKey: SharedStoreKey.instagramSelectionData),
            broadcastActive: broadcastActive,
            lastYouTubeShortsDetectionAt: date(forKey: SharedStoreKey.lastYouTubeShortsDetectionAt),
            lastInstagramReelsDetectionAt: date(forKey: SharedStoreKey.lastInstagramReelsDetectionAt),
            lastInstagramStoriesDetectionAt: date(
                forKey: SharedStoreKey.lastInstagramStoriesDetectionAt
            ),
            lastInstagramShieldPresentedAt: date(
                forKey: SharedStoreKey.lastInstagramShieldPresentedAt
            ),
            lastShieldActionInvokedAt: date(forKey: SharedStoreKey.lastShieldActionInvokedAt),
            realtimeShieldDiagnostics: {
                guard let data = d.data(forKey: SharedStoreKey.realtimeShieldDiagnostics),
                      let value = try? JSONDecoder().decode(RealtimeShieldDiagnostics.self, from: data) else {
                    return .empty
                }
                return value
            }()
        )
    }

    static func setToggle(site: String, feature: SiteFeature, enabled: Bool) throws -> SharedState {
        var state = snapshot()
        guard SiteFeature.available(for: site).contains(feature),
              var settings = state.toggles[site] else { throw SharedStoreError.invalidValue }
        // Strict mode permits strengthening an existing policy, but never
        // permits weakening it or enabling whole-site blocking.
        if state.isStrictModeActive && (!enabled || feature == .all) {
            throw SharedStoreError.strictModeActive
        }
        settings[feature] = enabled
        state.toggles[site] = settings
        d.set(state.toggles.mapValues { $0.dictionary }, forKey: SharedStoreKey.siteBlocking)
        NotificationCenter.default.post(name: .slowthWebSettingsChanged, object: nil)
        return state
    }

    static func claimFeedReminder(now: Date = Date()) -> Bool {
        if let timestamp = d.object(forKey: "lastFeedReminder") as? Double {
            let calendar = Calendar.current
            let previousDay = calendar.startOfDay(for: Date(timeIntervalSince1970: timestamp))
            let today = calendar.startOfDay(for: now)
            let elapsed = calendar.dateComponents([.day], from: previousDay, to: today).day ?? 0
            guard elapsed >= 7 else { return false }
        }
        d.set(now.timeIntervalSince1970, forKey: "lastFeedReminder")
        return true
    }

    static var pausesAllowedInStrictMode: Bool {
        d.object(forKey: "strictModeAllowsPauses") as? Bool ?? true
    }

    static func setPausesAllowedInStrictMode(_ allowed: Bool) throws {
        if snapshot().isStrictModeActive && allowed && !pausesAllowedInStrictMode {
            throw SharedStoreError.strictModeActive
        }
        d.set(allowed, forKey: "strictModeAllowsPauses")
        NotificationCenter.default.post(name: .slowthWebSettingsChanged, object: nil)
    }

    /// The saved end, corrected when the phone's date was changed since. All dates
    /// stay calendar dates for the interface and Safari.
    private static func resolvedStrictModeUntil() -> Date? {
        guard let stored = d.object(forKey: SharedStoreKey.strictModeUntil) as? Double, stored > 0 else { return nil }
        let now = StrictModeClock.Now.current()
        let saved = d.dictionary(forKey: SharedStoreKey.strictModeAnchor).flatMap(StrictModeClock.init)
        guard let clock = StrictModeClock.resolve(until: stored, anchor: saved, now: now) else { return nil }
        if clock != saved {
            // A changed date or a restart ends the first minute for turning it off:
            // its start can no longer be trusted, and must never move forward.
            if clock.until != stored || saved?.isSameBoot(now) == false { d.removeObject(forKey: SharedStoreKey.strictModeStartedAt) }
            if clock.until != stored {
                // Before the anchor: a reader in between rebuilds it from this date.
                d.set(clock.until, forKey: SharedStoreKey.strictModeUntil)
            }
            d.set(clock.dictionary, forKey: SharedStoreKey.strictModeAnchor)
        }
        return Date(timeIntervalSince1970: clock.until)
    }

    static func setStrictMode(_ enabled: Bool) throws -> SharedState {
        defer { NotificationCenter.default.post(name: .slowthWebSettingsChanged, object: nil) }
        var state = snapshot()
        // Repeated enable requests must not renew either the lock or its grace period.
        if state.isStrictModeActive && enabled { return state }
        if state.isStrictModeActive && !enabled && !state.canCancelStrictMode() {
            throw SharedStoreError.strictModeActive
        }
        if enabled {
            let startedAt = Date()
            let until = startedAt.addingTimeInterval(24 * 3600)
            state.strictModeUntil = until
            state.strictModeStartedAt = startedAt
            d.set(startedAt.timeIntervalSince1970, forKey: SharedStoreKey.strictModeStartedAt)
            d.set(until.timeIntervalSince1970, forKey: SharedStoreKey.strictModeUntil)
            d.removeObject(forKey: SharedStoreKey.strictModeAnchor)
            _ = resolvedStrictModeUntil()
        } else {
            state.strictModeUntil = nil
            state.strictModeStartedAt = nil
            d.removeObject(forKey: SharedStoreKey.strictModeUntil)
            d.removeObject(forKey: SharedStoreKey.strictModeStartedAt)
            d.removeObject(forKey: SharedStoreKey.strictModeAnchor)
        }
        return state
    }

    static func saveRules(json: Data, etag: String?) throws {
        let state = snapshot()
        if state.isStrictModeActive { throw SharedStoreError.strictModeActive }
        d.set(json, forKey: SharedStoreKey.rules)
        if let etag = etag, !etag.isEmpty {
            d.set(etag, forKey: SharedStoreKey.rulesEtag)
        }
        d.set(Date().timeIntervalSince1970, forKey: SharedStoreKey.rulesFetchedAt)
        NotificationCenter.default.post(name: .slowthWebSettingsChanged, object: nil)
    }

    static func rulesJSON() -> Data? {
        d.data(forKey: SharedStoreKey.rules)
    }

    static func rulesEtag() -> String? {
        d.string(forKey: SharedStoreKey.rulesEtag)
    }

    static func rulesLastAttemptAt() -> Date? {
        let ts = d.double(forKey: SharedStoreKey.rulesLastAttemptAt)
        return ts > 0 ? Date(timeIntervalSince1970: ts) : nil
    }

    static func setRulesLastAttemptAt(_ date: Date) {
        d.set(date.timeIntervalSince1970, forKey: SharedStoreKey.rulesLastAttemptAt)
    }

    static func setOnboardingDone(_ value: Bool) {
        d.set(value, forKey: SharedStoreKey.onboardingDone)
    }

    static func setSupportCardDismissed(_ value: Bool) {
        d.set(value, forKey: SharedStoreKey.supportCardDismissed)
    }

    // Local debug escape hatches. Keep these separate from the production
    // setters so Strict mode cannot be weakened through normal app flows.
    #if DEBUG
    static func resetStrictModeForDebug() {
        guard DebugMode.isEnabled else { return }
        d.removeObject(forKey: SharedStoreKey.strictModeUntil)
        d.removeObject(forKey: SharedStoreKey.strictModeStartedAt)
        d.removeObject(forKey: SharedStoreKey.strictModeAnchor)
    }
    #endif

    #if DEBUG
    static func resetTipsDisplayForDebug() {
        guard DebugMode.isEnabled else { return }
        d.set(false, forKey: SharedStoreKey.supportCardDismissed)
    }
    #endif

    // MARK: - Real-time (broadcast-gated) app blocking

    /// A failed coordinator write must not leave a newly saved binding ready
    /// for recording. Restore only this binding; never overwrite concurrent
    /// pause/rest state or unrelated app settings.
    static func withSelectionRollback(key: String, save: () throws -> Void) throws {
        let previous = d.object(forKey: key)
        do {
            try save()
        } catch {
            if let previous { d.set(previous, forKey: key) }
            else { d.removeObject(forKey: key) }
            d.synchronize()
            throw error
        }
    }

    /// Read-only readiness shared by the host and ReplayKit. No flags or permissions
    /// can substitute for a decoded, single-app binding (pause-only apps count).
    static func hasRecordingSelection() -> Bool {
        #if os(iOS) && canImport(FamilyControls)
        if GroupedApps.isEnabled { return GroupedApps.selection != nil }
        #endif
        #if (os(iOS) && canImport(FamilyControls)) || RECORDING_SELECTION_TESTS
        let keys = [SharedStoreKey.youtubeSelectionData, SharedStoreKey.instagramSelectionData,
                    SharedStoreKey.facebookSelectionData, SharedStoreKey.xSelectionData,
                    "pauseOnly.tiktok.selection", "pauseOnly.snapchat.selection"]
        return keys.contains { key in
            guard let data = d.data(forKey: key),
                  let selection = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) else { return false }
            return selection.applicationTokens.count == 1
                && selection.categoryTokens.isEmpty && selection.webDomainTokens.isEmpty
        }
        #else
        return false
        #endif
    }

    static func youtubeSelectionData() -> Data? {
        d.data(forKey: SharedStoreKey.youtubeSelectionData)
    }

    static func hasValidYouTubeSelection() -> Bool {
        #if os(iOS) && canImport(FamilyControls)
        guard let data = youtubeSelectionData(),
              let selection = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) else {
            return false
        }
        return selection.applicationTokens.count == 1
            && selection.categoryTokens.isEmpty
            && selection.webDomainTokens.isEmpty
        #else
        return false
        #endif
    }

    // Picking (or repointing) which app gets shielded is a loosening move while
    // strict mode is active (it changes what's blocked), so gate it the same
    // disable-direction way as setRealtimeShieldEnabled/setStrictMode(false).
    static func setYouTubeSelectionData(_ data: Data?) throws {
        // Strict mode permits the initial binding (which only adds
        // protection), but freezes an already selected app in place.
        if snapshot().isStrictModeActive && hasValidYouTubeSelection() {
            throw SharedStoreError.strictModeActive
        }
        if let data = data {
            d.set(data, forKey: SharedStoreKey.youtubeSelectionData)
        } else {
            d.removeObject(forKey: SharedStoreKey.youtubeSelectionData)
            d.set(false, forKey: SharedStoreKey.youtubeShieldRestoreDeferred)
            d.removeObject(forKey: SharedStoreKey.softYouTubeMonitorGeneration)
        }
    }

    static func clearYouTubeSelection() throws {
        if snapshot().isStrictModeActive { throw SharedStoreError.strictModeActive }
        d.removeObject(forKey: SharedStoreKey.youtubeSelectionData)
        d.set(false, forKey: SharedStoreKey.realtimeYouTubeBlockingEnabled)
        d.set(false, forKey: SharedStoreKey.youtubeShieldRestoreDeferred)
        d.removeObject(forKey: SharedStoreKey.softYouTubeMonitorGeneration)
    }

    static func instagramSelectionData() -> Data? {
        d.data(forKey: SharedStoreKey.instagramSelectionData)
    }

    static func facebookSelectionData() -> Data? {
        d.data(forKey: SharedStoreKey.facebookSelectionData)
    }

    static func xSelectionData() -> Data? {
        d.data(forKey: SharedStoreKey.xSelectionData)
    }

    static func hasValidInstagramSelection() -> Bool {
        #if os(iOS) && canImport(FamilyControls)
        guard let data = instagramSelectionData(),
              let selection = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) else {
            return false
        }
        return selection.applicationTokens.count == 1
            && selection.categoryTokens.isEmpty
            && selection.webDomainTokens.isEmpty
        #else
        return false
        #endif
    }

    static func hasValidFacebookSelection() -> Bool {
        #if os(iOS) && canImport(FamilyControls)
        guard let data = facebookSelectionData(),
              let selection = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) else {
            return false
        }
        return selection.applicationTokens.count == 1
            && selection.categoryTokens.isEmpty
            && selection.webDomainTokens.isEmpty
        #else
        return false
        #endif
    }

    static func hasValidXSelection() -> Bool {
        #if os(iOS) && canImport(FamilyControls)
        guard let data = xSelectionData(),
              let selection = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) else {
            return false
        }
        return selection.applicationTokens.count == 1
            && selection.categoryTokens.isEmpty
            && selection.webDomainTokens.isEmpty
        #else
        return false
        #endif
    }

    static func setInstagramSelectionData(_ data: Data?) throws {
        // Strict mode permits the initial binding, but not replacing it.
        if snapshot().isStrictModeActive && hasValidInstagramSelection() {
            throw SharedStoreError.strictModeActive
        }
        if let data = data {
            d.set(data, forKey: SharedStoreKey.instagramSelectionData)
        } else {
            d.removeObject(forKey: SharedStoreKey.instagramSelectionData)
        }
    }

    static func setFacebookSelectionData(_ data: Data?) throws {
        // Strict mode permits the initial binding, but not replacing it.
        if snapshot().isStrictModeActive && hasValidFacebookSelection() {
            throw SharedStoreError.strictModeActive
        }
        if let data = data {
            d.set(data, forKey: SharedStoreKey.facebookSelectionData)
        } else {
            d.removeObject(forKey: SharedStoreKey.facebookSelectionData)
        }
    }

    static func setXSelectionData(_ data: Data?) throws {
        // Strict mode permits the initial binding, but not replacing it.
        if snapshot().isStrictModeActive && hasValidXSelection() {
            throw SharedStoreError.strictModeActive
        }
        if let data = data {
            d.set(data, forKey: SharedStoreKey.xSelectionData)
        } else {
            d.removeObject(forKey: SharedStoreKey.xSelectionData)
        }
    }

    static func clearInstagramSelection() throws {
        if snapshot().isStrictModeActive { throw SharedStoreError.strictModeActive }
        d.removeObject(forKey: SharedStoreKey.instagramSelectionData)
        d.set(false, forKey: SharedStoreKey.realtimeInstagramReelsBlockingEnabled)
        d.set(false, forKey: SharedStoreKey.realtimeInstagramStoriesBlockingEnabled)
    }

    static func clearFacebookSelection() throws {
        if snapshot().isStrictModeActive { throw SharedStoreError.strictModeActive }
        d.removeObject(forKey: SharedStoreKey.facebookSelectionData)
        d.set(false, forKey: SharedStoreKey.realtimeFacebookReelsBlockingEnabled)
        d.set(false, forKey: SharedStoreKey.realtimeFacebookStoriesBlockingEnabled)
    }

    static func clearXSelection() throws {
        if snapshot().isStrictModeActive { throw SharedStoreError.strictModeActive }
        d.removeObject(forKey: SharedStoreKey.xSelectionData)
        d.set(false, forKey: SharedStoreKey.realtimeXReelsBlockingEnabled)
    }

    // Enabling stricter blocking is never blocked by strict mode (mirrors
    // setStrictMode's own asymmetry) — only turning it back off is.
    #if os(iOS) && canImport(FamilyControls)
    // This is effective authorization state, not a user switch. Revoking system
    // permission must turn protection off even while a strict lock is stored.
    static func syncRealtimeShieldAuthorization(_ status: AuthorizationStatus) {
        let authorized = IOSProtectionAuthorization.approved(status)
        d.set(authorized, forKey: SharedStoreKey.realtimeShieldEnabled)
        if !authorized {
            d.set(false, forKey: SharedStoreKey.youtubeShieldRestoreDeferred)
            d.removeObject(forKey: SharedStoreKey.softYouTubeMonitorGeneration)
        }
    }
    #endif

    static func setRealtimeShieldEnabled(_ enabled: Bool) throws -> SharedState {
        var state = snapshot()
        if state.isStrictModeActive && !enabled { throw SharedStoreError.strictModeActive }
        state.realtimeShieldEnabled = enabled
        d.set(enabled, forKey: SharedStoreKey.realtimeShieldEnabled)
        if !enabled {
            d.set(false, forKey: SharedStoreKey.youtubeShieldRestoreDeferred)
            d.removeObject(forKey: SharedStoreKey.softYouTubeMonitorGeneration)
        }
        return snapshot()
    }

    static func setRealtimeYouTubeBlockingEnabled(_ enabled: Bool) throws -> SharedState {
        var state = snapshot()
        if state.isStrictModeActive && !enabled { throw SharedStoreError.strictModeActive }
        if enabled && !hasValidYouTubeSelection() { throw SharedStoreError.invalidValue }
        state.realtimeYouTubeBlockingEnabled = enabled
        d.set(enabled, forKey: SharedStoreKey.realtimeYouTubeBlockingEnabled)
        if !enabled {
            d.set(false, forKey: SharedStoreKey.youtubeShieldRestoreDeferred)
            d.removeObject(forKey: SharedStoreKey.softYouTubeMonitorGeneration)
        }
        return snapshot()
    }

    // Soft mode is a deliberate weakening: while Slowth is foregrounded,
    // YouTube remains unshielded; after Slowth leaves the foreground (or
    // ReplayKit stops), YouTube gets a one-second usage threshold before its
    // shield returns. Strict mode normally blocks enabling soft mode; the
    // initial app binding may explicitly authorize that one-time setup.
    static func setSoftYouTubeBlockingEnabled(
        _ enabled: Bool,
        allowInitialStrictActivation: Bool = false
    ) throws -> SharedState {
        #if os(iOS)
        return try BlockingSettings.setSoftYouTubeBlockingEnabled(enabled,
            allowInitialStrictActivation: allowInitialStrictActivation)
        #else
        let state = snapshot()
        if state.isStrictModeActive && enabled && !allowInitialStrictActivation {
            throw SharedStoreError.strictModeActive
        }
        if enabled && !state.realtimeYouTubeBlockingEnabled {
            throw SharedStoreError.invalidValue
        }
        d.set(enabled, forKey: SharedStoreKey.softYouTubeBlockingEnabled)
        if !enabled {
            d.set(false, forKey: SharedStoreKey.youtubeShieldRestoreDeferred)
            d.removeObject(forKey: SharedStoreKey.softYouTubeMonitorGeneration)
        }
        return snapshot()
        #endif
    }

    static func setRealtimeInstagramReelsBlockingEnabled(_ enabled: Bool) throws -> SharedState {
        var state = snapshot()
        if state.isStrictModeActive && !enabled { throw SharedStoreError.strictModeActive }
        if enabled && !hasValidInstagramSelection() { throw SharedStoreError.invalidValue }
        state.realtimeInstagramReelsBlockingEnabled = enabled
        d.set(enabled, forKey: SharedStoreKey.realtimeInstagramReelsBlockingEnabled)
        return state
    }

    static func setRealtimeFacebookReelsBlockingEnabled(_ enabled: Bool) throws -> SharedState {
        var state = snapshot()
        if state.isStrictModeActive && !enabled { throw SharedStoreError.strictModeActive }
        if enabled && !hasValidFacebookSelection() { throw SharedStoreError.invalidValue }
        state.realtimeFacebookReelsBlockingEnabled = enabled
        d.set(enabled, forKey: SharedStoreKey.realtimeFacebookReelsBlockingEnabled)
        return state
    }

    static func setRealtimeXReelsBlockingEnabled(_ enabled: Bool) throws -> SharedState {
        var state = snapshot()
        if state.isStrictModeActive && !enabled { throw SharedStoreError.strictModeActive }
        if enabled && !hasValidXSelection() { throw SharedStoreError.invalidValue }
        state.realtimeXReelsBlockingEnabled = enabled
        d.set(enabled, forKey: SharedStoreKey.realtimeXReelsBlockingEnabled)
        return state
    }

    static func setRealtimeInstagramStoriesBlockingEnabled(_ enabled: Bool) throws -> SharedState {
        var state = snapshot()
        if state.isStrictModeActive && !enabled { throw SharedStoreError.strictModeActive }
        if enabled && !hasValidInstagramSelection() { throw SharedStoreError.invalidValue }
        state.realtimeInstagramStoriesBlockingEnabled = enabled
        d.set(enabled, forKey: SharedStoreKey.realtimeInstagramStoriesBlockingEnabled)
        return state
    }

    static func setRealtimeFacebookStoriesBlockingEnabled(_ enabled: Bool) throws -> SharedState {
        var state = snapshot()
        if state.isStrictModeActive && !enabled { throw SharedStoreError.strictModeActive }
        if enabled && !hasValidFacebookSelection() { throw SharedStoreError.invalidValue }
        state.realtimeFacebookStoriesBlockingEnabled = enabled
        d.set(enabled, forKey: SharedStoreKey.realtimeFacebookStoriesBlockingEnabled)
        return state
    }

    // Internal lifecycle state shared by the host app and broadcast extension.
    // This is not a user setting, so Strict mode does not gate it.
    static func setYouTubeShieldRestoreDeferred(_ deferred: Bool) {
        d.set(deferred, forKey: SharedStoreKey.youtubeShieldRestoreDeferred)
    }

    static func isSlowthAppForeground() -> Bool {
        d.synchronize()
        return d.bool(forKey: SharedStoreKey.slowthAppForeground)
    }

    static func setSlowthAppForeground(_ foreground: Bool) {
        d.set(foreground, forKey: SharedStoreKey.slowthAppForeground)
        d.synchronize()
    }

    static func softYouTubeMonitorGeneration() -> String? {
        d.synchronize()
        return d.string(forKey: SharedStoreKey.softYouTubeMonitorGeneration)
    }

    static func setSoftYouTubeMonitorGeneration(_ generation: String?) {
        if let generation {
            d.set(generation, forKey: SharedStoreKey.softYouTubeMonitorGeneration)
        } else {
            d.removeObject(forKey: SharedStoreKey.softYouTubeMonitorGeneration)
        }
        d.synchronize()
    }

    @discardableResult
    static func clearSoftYouTubeMonitorGeneration(ifMatching generation: String) -> Bool {
        guard softYouTubeMonitorGeneration() == generation else { return false }
        setSoftYouTubeMonitorGeneration(nil)
        return true
    }

    static func clearRetiredDeviceActivityState() {
        d.removeObject(forKey: "lastInstagramUsageThresholdAt")
    }

    static func setLastYouTubeShortsDetectionAt(_ date: Date) {
        d.set(date.timeIntervalSince1970, forKey: SharedStoreKey.lastYouTubeShortsDetectionAt)
    }

    static func setLastInstagramReelsDetectionAt(_ date: Date) {
        d.set(date.timeIntervalSince1970, forKey: SharedStoreKey.lastInstagramReelsDetectionAt)
    }

    static func setLastFacebookReelsDetectionAt(_ date: Date) {
        d.set(date.timeIntervalSince1970, forKey: SharedStoreKey.lastFacebookReelsDetectionAt)
    }

    static func setLastXReelsDetectionAt(_ date: Date) {
        d.set(date.timeIntervalSince1970, forKey: SharedStoreKey.lastXReelsDetectionAt)
    }

    static func setLastInstagramStoriesDetectionAt(_ date: Date) {
        d.set(date.timeIntervalSince1970, forKey: SharedStoreKey.lastInstagramStoriesDetectionAt)
    }

    static func setLastFacebookStoriesDetectionAt(_ date: Date) {
        d.set(date.timeIntervalSince1970, forKey: SharedStoreKey.lastFacebookStoriesDetectionAt)
    }

    static func setLastInstagramShieldPresentedAt(_ date: Date) {
        d.set(date.timeIntervalSince1970, forKey: SharedStoreKey.lastInstagramShieldPresentedAt)
    }

    // Diagnostic only: confirms the Shield Action Extension is actually being
    // invoked by the OS, independent of what it does afterwards.
    static func setLastShieldActionInvokedAt(_ date: Date) {
        d.set(date.timeIntervalSince1970, forKey: SharedStoreKey.lastShieldActionInvokedAt)
    }

    static func requestRealtimeRecordingPrompt(at date: Date = Date(), target: String? = nil, navigationToken: Data? = nil) {
        let defaults = d
        if let navigationToken { defaults.set(navigationToken, forKey: "realtimeRecordingNavigationToken") }
        else { defaults.removeObject(forKey: "realtimeRecordingNavigationToken") }
        if let target {
            defaults.set(target, forKey: "realtimeRecordingPromptTarget")
        } else {
            defaults.removeObject(forKey: "realtimeRecordingPromptTarget")
        }
        defaults.set(date.timeIntervalSince1970,
                     forKey: SharedStoreKey.realtimeRecordingPromptRequestedAt)
        defaults.synchronize()
    }

    static func consumeRealtimeRecordingPromptRequest() -> Bool {
        var target: String?
        return consumeRealtimeRecordingPromptRequest(target: &target)
    }

    static func consumeRealtimeRecordingPromptRequest(target: inout String?) -> Bool {
        var navigationToken: Data?
        return consumeRealtimeRecordingPromptRequest(target: &target, navigationToken: &navigationToken)
    }

    static func consumeRealtimeRecordingPromptRequest(target: inout String?, navigationToken: inout Data?) -> Bool {
        let defaults = d
        defaults.synchronize()
        guard defaults.double(forKey: SharedStoreKey.realtimeRecordingPromptRequestedAt) > 0 else {
            return false
        }
        navigationToken = defaults.data(forKey: "realtimeRecordingNavigationToken")
        defaults.removeObject(forKey: "realtimeRecordingNavigationToken")
        target = defaults.string(forKey: "realtimeRecordingPromptTarget")
        defaults.removeObject(forKey: "realtimeRecordingPromptTarget")
        defaults.removeObject(forKey: SharedStoreKey.realtimeRecordingPromptRequestedAt)
        defaults.synchronize()
        return true
    }

    static func setRealtimeShieldDiagnostics(_ diagnostics: RealtimeShieldDiagnostics) {
        guard let data = try? JSONEncoder().encode(diagnostics) else { return }
        d.set(data, forKey: SharedStoreKey.realtimeShieldDiagnostics)
    }
}
