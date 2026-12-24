// Pure policy: inputs are facts captured by the coordinator under its existing
// transaction. No clocks, defaults, Apple frameworks or storage are read here.
import Foundation

struct BlockingContext {
    var target = "youtube"
    var enabled = true
    var recording = false
    var foreground = false
    var pauseOnly = false
    var activePause = false
    var inferenceFailed = false
    var pendingRest = false
    var graceActive = false
    var soft = false
    var deferred = false
    var validSelection = true
    var currentGeneration = true
    var requestedShield = false
    var recorderRequest = false
    var runtimeFresh = false
    var runtimeWantsShield = true
    var bindingChanged = false
    var currentBinding = true
}

enum BlockingEvent {
    case shieldRequest, pauseEnded, hostAtRest
    case hostOpened, hostClosed, recordingStarted, recordingStopped
    case usageThreshold, monitorEligibility, monitorFailed
    case observation, contentDetected
}

struct BlockingDecision {
    enum Detection { case accept, suppress, unavailable, stale }
    var detection: Detection? = nil
    enum Shield { case keep, block, clear }
    enum Monitor { case keep, stop, start }
    var shield: Shield = .keep
    var monitor: Monitor = .keep
    var deferred: Bool? = nil
    var useRequestedSelection = false
    var resetObservations = false
    var reason: String
}

enum BlockingRules {
    // ShieldSettings.applications accepts at most 50 application tokens.
    static let maximumSelectedApplications = 50

    static func supportsApplicationCount(_ count: Int) -> Bool {
        (0...maximumSelectedApplications).contains(count)
    }

    // Whole categories are shielded as categories (ShieldSettings.applicationCategories),
    // outside the 50-app limit; iOS accepts up to 50 category tokens.
    static let maximumSelectedCategories = 50

    static func supportsCategoryCount(_ count: Int) -> Bool {
        (0...maximumSelectedCategories).contains(count)
    }

    static let restSeconds: Double = 5 // Cap: the longest step of IOSPauseLedger.restSecondSteps.
    static let navigationGraceSeconds: Double = 3
    static let softUsageSeconds = 1

    enum SettingsRejection { case strict, youtubeDisabled }
    static func softModeRejection(enabling: Bool, strict: Bool, initialActivation: Bool,
                                  youtubeEnabled: Bool) -> SettingsRejection? {
        if strict && enabling && !initialActivation { return .strict }
        if enabling && !youtubeEnabled { return .youtubeDisabled }
        return nil
    }

    static func decide(_ c: BlockingContext, _ event: BlockingEvent) -> BlockingDecision {
        switch event {
        case .contentDetected:
            if !c.recording || !c.enabled || c.pauseOnly {
                return .init(detection: .unavailable, reason: "Detection service inactive")
            }
            if !c.currentBinding { return .init(detection: .stale, reason: "Selection or revision changed") }
            if c.inferenceFailed { return .init(detection: .unavailable, reason: "Classifier unavailable") }
            if c.activePause { return .init(detection: .suppress, resetObservations: true, reason: "Paused observations discarded") }
            return .init(detection: .accept, reason: "Create or retain detection rest")
        case .observation:
            return .init(resetObservations: c.bindingChanged || c.activePause || c.graceActive,
                         reason: "Discard observations across bindings, pauses and grace")
        case .shieldRequest:
            if c.activePause { return .init(shield: .clear, reason: "Active ordinary pause") }
            // A stopped Broadcast may clear only while soft YouTube still has
            // its usage deferral. Rest and requested-shield checks below still win.
            let softRecorderDeferral = c.target == "youtube" && c.soft && c.deferred
            if c.enabled && c.recorderRequest && !c.recording && !softRecorderDeferral {
                return .init(shield: .block, reason: "Stopped recorder cannot clear protection")
            }
            if c.enabled && !c.pauseOnly {
                if c.recording && c.inferenceFailed { return .init(shield: .block, reason: "Classifier unavailable") }
                if c.pendingRest { return .init(shield: .block, reason: "Rest unfinished") }
                if c.recording && c.graceActive { return .init(shield: .clear, reason: "Committed navigation grace") }
            }
            return .init(shield: c.requestedShield ? .block : .clear, useRequestedSelection: true, reason: "Current runtime request")
        case .pauseEnded:
            if !c.enabled || !c.validSelection { return .init(shield: .clear, reason: "Service unconfigured") }
            if c.recording && c.inferenceFailed { return .init(shield: .block, reason: "Classifier unavailable") }
            if c.pendingRest { return .init(shield: .block, reason: "Rest unfinished") }
            if c.pauseOnly { return .init(shield: .block, reason: "Recording independent protection") }
            if !c.recording && c.target == "youtube" && c.soft && c.deferred {
                return .init(shield: .clear, reason: "Soft YouTube usage pending")
            }
            return .init(shield: !c.recording || !c.runtimeFresh || c.runtimeWantsShield ? .block : .clear,
                         reason: "Restore current recorder intent or default protection")
        case .hostAtRest:
            if c.recording { return .init(reason: "Recorder owns runtime protection") }
            if !c.enabled || !c.validSelection { return .init(shield: .clear, reason: "Service unconfigured") }
            if c.target == "youtube" && (c.deferred || (c.soft && c.foreground)) {
                return .init(shield: .clear, reason: "Soft YouTube navigation")
            }
            return .init(shield: .block, reason: "Stopped recording")
        case .recordingStarted:
            return .init(shield: c.enabled && c.inferenceFailed ? .block : .clear,
                         resetObservations: true, reason: "Recording startup classification availability")
        case .hostOpened:
            if c.recording { return .init(monitor: .stop, reason: "Recording active") }
            if c.enabled && c.soft {
                return .init(shield: .clear, monitor: .stop, deferred: true, reason: "Slowth foreground window")
            }
            return .init(monitor: .stop, deferred: false, reason: "Normal mode")
        case .hostClosed, .recordingStopped:
            if c.recording || !c.enabled || !c.soft {
                return .init(monitor: .stop, deferred: event == .recordingStopped ? false : nil, reason: "Soft mode inactive")
            }
            if event == .recordingStopped && c.foreground {
                return .init(shield: .clear, monitor: .stop, deferred: true, reason: "Slowth foreground window")
            }
            return .init(shield: .clear, monitor: .start, deferred: true, reason: "Wait for one second of YouTube use")
        case .monitorEligibility, .usageThreshold:
            if !c.currentGeneration {
                return .init(monitor: .stop, reason: "Stale callback")
            }
            if !c.enabled || !c.soft || !c.deferred || c.recording || c.foreground || !c.validSelection {
                return .init(monitor: .stop, reason: "Monitor ineligible")
            }
            if event == .monitorEligibility { return .init(monitor: .start, reason: "Eligible usage monitor") }
            return .init(shield: .block, monitor: .stop, deferred: false, reason: "Usage threshold reached")
        case .monitorFailed:
            return .init(shield: .block, deferred: false, reason: "Monitor registration failed")
        }
    }
}

/// Content filters are shared by all selected apps. App identity stays opaque.
struct GroupedContentRules: Equatable {
    enum Kind: String, Codable { case shortVideos, stories }
    var shortVideos = true
    var stories = true
    var hasEnabledContent: Bool { shortVideos || stories }

    func detectedKinds(shortVideoHits: [Int], storyHits: [Int], requiredHits: Int) -> Set<Kind> {
        var result = Set<Kind>()
        if shortVideos && shortVideoHits.contains(where: { $0 >= requiredHits }) { result.insert(.shortVideos) }
        if stories && storyHits.contains(where: { $0 >= requiredHits }) { result.insert(.stories) }
        return result
    }

    func detects(shortVideoHits: [Int], storyHits: [Int], requiredHits: Int) -> Bool {
        !detectedKinds(shortVideoHits: shortVideoHits, storyHits: storyHits, requiredHits: requiredHits).isEmpty
    }

    func blockedTokens<Token: Hashable & Codable>(from tokens: Set<Token>, kinds: Set<Kind>,
                                                 exceptions: [GroupedContentException<Token>]) -> Set<Token> {
        tokens.filter { token in
            let exception = exceptions.first { $0.token == token }
            return (shortVideos && kinds.contains(.shortVideos) && exception?.allowShortVideos != true) ||
                   (stories && kinds.contains(.stories) && exception?.allowStories != true)
        }
    }
}

struct GroupedContentException<Token: Hashable & Codable>: Codable, Equatable {
    var token: Token
    var allowShortVideos = false
    var allowStories = false
    var isException: Bool { allowShortVideos || allowStories }
}

/// Stored per opaque app token. Missing entries use safe defaults for new apps.
struct AppBlockingSettings<Token: Hashable & Codable>: Codable, Equatable {
    var token: Token
    var shortVideos = true
    var stories = true
    var soft = false
    /// When the app joined the list. Absent in data written before Add/Remove.
    var added: Date? = nil
    /// Closed during recording too, whatever is on screen; only a pause opens it.
    /// Absent in data written before this setting. Soft blocking waits meanwhile.
    var whole: Bool? = nil
    var isWhole: Bool { whole == true }
    func weakens(_ old: Self) -> Bool {
        (old.isWhole && !isWhole) || (old.shortVideos && !shortVideos) || (old.stories && !stories) || (!old.soft && soft)
    }
}

struct AppBlockingConfiguration<Token: Hashable & Codable>: Codable {
    var version = 2
    var apps: [AppBlockingSettings<Token>] = []
    func settings(for token: Token) -> AppBlockingSettings<Token> {
        apps.first { $0.token == token } ?? .init(token: token)
    }
    mutating func set(_ settings: AppBlockingSettings<Token>) {
        apps.removeAll { $0.token == settings.token }
        apps.append(settings)
    }
    /// Records a first-seen date for each token that has none; existing dates are kept.
    func stampingAdded(_ tokens: Set<Token>, at date: Date) -> Self {
        var value = self
        for token in tokens where settings(for: token).added == nil {
            var entry = settings(for: token)
            entry.added = date
            value.set(entry)
        }
        return value
    }
    func removing(_ token: Token) -> Self {
        var value = self
        value.apps.removeAll { $0.token == token }
        return value
    }
    static func migrate(tokens: Set<Token>, rules: GroupedContentRules,
                        exceptions: [GroupedContentException<Token>], softTokens: Set<Token>) -> Self {
        Self(apps: tokens.map { token in
            let exception = exceptions.first { $0.token == token }
            return .init(token: token, shortVideos: rules.shortVideos && exception?.allowShortVideos != true,
                         stories: rules.stories && exception?.allowStories != true, soft: softTokens.contains(token))
        })
    }
}

/// One generation with independent, one-shot events; consuming one app leaves others armed.
struct GroupedSoftSession<Token: Hashable & Codable>: Codable {
    var generation: String
    var events: [String: Token]
    /// Saved but not watched yet: its apps stay shielded until the monitor is armed.
    var pending: Bool? = nil
    /// Apps the previous session still held open; they stay open while this one is armed.
    var kept: [Token]? = nil
    /// The previous session's generation: its monitor watches `kept` until then.
    var keptBy: String? = nil
    var watchedGenerations: Set<String> { Set([generation, keptBy].compactMap { $0 }) }
    var openTokens: [Token] { pending == true ? kept ?? [] : Array(events.values) }
    mutating func consume(_ event: String, generation: String) -> Token? {
        guard self.generation == generation else { return nil }
        return events.removeValue(forKey: event)
    }
}
