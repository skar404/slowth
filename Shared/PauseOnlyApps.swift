import Foundation

/// User-confirmed navigation only. Never used to select a Shield or grant access.
enum ShieldNavigationBindings {
    private static let key = "shield.navigationBindings.v1"
    private struct Entry: Codable {
        let token: Data
        let target: String
        let selection: Data
    }
    struct Choice {
        let token: Data
        let selections: [String: Data]
    }
    private static func entries(_ defaults: UserDefaults) -> [Entry] {
        guard let data = defaults.data(forKey: key),
              let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        return entries
    }
    static func target(for token: Data, selections: [String: Data], defaults: UserDefaults) -> String? {
        entries(defaults).first {
            $0.token == token && selections[$0.target] == $0.selection
        }?.target
    }
    static func confirm(_ choice: Choice, target: String, selections: [String: Data], defaults: UserDefaults) {
        guard let selection = choice.selections[target], selections[target] == selection else { return }
        var entries = entries(defaults).filter {
            $0.token != choice.token && selections[$0.target] == $0.selection
        }
        entries.append(Entry(token: choice.token, target: target, selection: selection))
        defaults.set(try? JSONEncoder().encode(Array(entries.suffix(32))), forKey: key)
        defaults.synchronize()
    }
    static func invalidate(_ target: String, defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(entries(defaults).filter { $0.target != target }), forKey: key)
        defaults.synchronize()
    }
}

#if os(iOS) && canImport(FamilyControls)
import Foundation
import FamilyControls
import ManagedSettings
#if DEBUG
import CryptoKit
#endif

/// Whole-app protection independent of the recording/classifier settings.
/// Selection data stays native-only; Safari's settings contract is unchanged.
enum PauseOnlyApps {
    static let targets = ["tiktok", "snapchat"]
    static func contains(_ target: String) -> Bool { targets.contains(target) }
    /// Refresh at extension entry points, before resolving a newly configured app.
    static func refreshSelections() {
        AppGroup.defaults.synchronize()
    }

    static func target(containing token: ApplicationToken) -> String? {
        targets.first { selection($0)?.applicationTokens.contains(token) == true }
    }

    /// The enforcing store can retain the system's current representation even
    /// when a token delivered to a shield differs from the persisted picker token.
    /// Ambiguous matches must not guess which app the user opened.
    static func systemTarget(containing token: ApplicationToken) -> String? {
        let services = ["youtube", "instagram", "facebook", "x"] + targets
        let matches = services.filter {
            ManagedSettingsStore(named: .init("RealtimeShield." + $0))
                .shield.applications?.contains(token) == true
        }
        return matches.count == 1 ? matches[0] : nil
    }

    static func data(_ target: String) -> Data? {
        guard contains(target) else { return nil }
        return AppGroup.defaults.data(forKey: "pauseOnly.\(target).selection")
    }
    static func selection(_ target: String) -> FamilyActivitySelection? {
        guard let data = data(target),
              let selection = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data),
              selection.applicationTokens.count == 1,
              selection.categoryTokens.isEmpty, selection.webDomainTokens.isEmpty else { return nil }
        return selection
    }
    /// Bounded, local-only routing diagnostics for physical-device Debug builds.
    /// Store token fingerprints, never tokens or screen content.
    static func recordRouting(_ stage: String, token: ApplicationToken? = nil,
                              target: String? = nil, appName: String? = nil, source: String? = nil) {
        #if DEBUG
        func fingerprint(_ token: ApplicationToken) -> String {
            guard let data = try? JSONEncoder().encode(token) else { return "unencodable" }
            return SHA256.hash(data: data).prefix(6).map { String(format: "%02x", $0) }.joined()
        }
        let defaults = AppGroup.defaults
        let key = "debug.pauseOnlyRouting." + (Bundle.main.bundleIdentifier ?? "unknown")
        var events = defaults.array(forKey: key) as? [[String: Any]] ?? []
        var event: [String: Any] = ["at": Date().timeIntervalSince1970,
                                    "stage": stage, "target": target ?? "unmatched"]
        event["callback"] = token.map(fingerprint) ?? "none"
        let name = appName?.lowercased() ?? ""
        event["knownApp"] = name.contains("snapchat") ? "snapchat" : name.contains("tiktok") ? "tiktok" : "other-or-unavailable"
        event["hasName"] = appName != nil
        event["source"] = source ?? "token"
        for service in targets {
            event[service] = selection(service)?.applicationTokens.map(fingerprint).sorted() ?? []
        }
        for service in ["youtube", "instagram", "facebook", "x"] + targets {
            event["system." + service] = ManagedSettingsStore(named: .init("RealtimeShield." + service))
                .shield.applications?.map(fingerprint).sorted() ?? []
        }
        events.append(event)
        defaults.set(Array(events.suffix(12)), forKey: key)
        defaults.synchronize()
        #endif
    }

    static func save(_ selection: FamilyActivitySelection, target: String) throws {
        guard contains(target) else { throw SharedStoreError.invalidValue }
        let empty = selection.applicationTokens.isEmpty && selection.categoryTokens.isEmpty && selection.webDomainTokens.isEmpty
        guard empty || (selection.applicationTokens.count == 1 && selection.categoryTokens.isEmpty && selection.webDomainTokens.isEmpty) else {
            throw SharedStoreError.invalidValue
        }
        if SharedStore.snapshot().isStrictModeActive && (empty || self.selection(target) != nil) {
            throw SharedStoreError.strictModeActive
        }
        let key = "pauseOnly.\(target).selection"
        let defaults = AppGroup.defaults
        if empty { defaults.removeObject(forKey: key) }
        else { defaults.set(try JSONEncoder().encode(selection), forKey: key) }
        // Publish before ManagedSettings can invoke either shield extension.
        defaults.synchronize()
        recordRouting("saved", target: target)
    }
}
#endif

#if (os(iOS) && canImport(FamilyControls)) || GROUPED_APPS_TESTS
/// MVP: a single opaque application set owns one pause and one detection rest.
/// Legacy selections remain stored for rollback, but do not enforce after opt-in.
enum GroupedApps {
    static let settingsKey = "groupedApps.settings.v2"
    static let softSessionKey = "groupedApps.softSession.v2"
    static var configuration: AppBlockingConfiguration<ApplicationToken>? {
        guard let data = AppGroup.defaults.data(forKey: settingsKey),
              let value = DecodeCache.shared.value(settingsKey, data, {
                  try? JSONDecoder().decode(AppBlockingConfiguration<ApplicationToken>.self, from: $0)
              }),
              value.version == 2 else { return nil }
        return value
    }
    static var usesAppSettings: Bool { isEnabled && configuration != nil }
    static func settings(for token: ApplicationToken) -> AppBlockingSettings<ApplicationToken> {
        configuration?.settings(for: token) ?? .init(token: token,
            shortVideos: legacyContentRules.shortVideos && !exception(for: token).allowShortVideos,
            stories: legacyContentRules.stories && !exception(for: token).allowStories,
            soft: softSelection?.applicationTokens.contains(token) == true)
    }
    /// Called only under the coordinator lock, before changing the selected tokens.
    static func migrateSettings() throws {
        if let data = AppGroup.defaults.data(forKey: settingsKey) {
            let existing = try JSONDecoder().decode(AppBlockingConfiguration<ApplicationToken>.self, from: data)
            guard existing.version == 2 else { throw SharedStoreError.invalidValue }
            return
        }
        let value = AppBlockingConfiguration.migrate(tokens: savedSelection?.applicationTokens ?? [],
            rules: legacyContentRules, exceptions: exceptions, softTokens: softSelection?.applicationTokens ?? [])
        try saveConfiguration(value)
    }
    private static func saveConfiguration(_ value: AppBlockingConfiguration<ApplicationToken>) throws {
        AppGroup.defaults.set(try JSONEncoder().encode(value), forKey: settingsKey)
        AppGroup.defaults.synchronize()
    }
    static func setSettings(_ settings: AppBlockingSettings<ApplicationToken>) throws {
        guard selection?.applicationTokens.contains(settings.token) == true else { throw SharedStoreError.invalidValue }
        try migrateSettings()
        guard var value = configuration else { throw SharedStoreError.invalidValue }
        if SharedStore.snapshot().isStrictModeActive && settings.weakens(value.settings(for: settings.token)) {
            throw SharedStoreError.strictModeActive
        }
        value.set(settings)
        try saveConfiguration(value)
    }
    /// Rules of apps taken over from the older settings. They already applied, so
    /// Strict mode has nothing to refuse. Called only under the coordinator lock.
    static func adoptLegacy(_ settings: [AppBlockingSettings<ApplicationToken>]) throws {
        guard !settings.isEmpty else { return }
        try migrateSettings()
        guard var value = configuration else { throw SharedStoreError.invalidValue }
        for settings in settings { value.set(settings) }
        try saveConfiguration(value)
    }
    static func addedDate(for token: ApplicationToken) -> Date? { configuration?.settings(for: token).added }
    /// The picker only adds: apps unchecked there stay protected.
    static func adding(_ picked: Set<ApplicationToken>) -> Set<ApplicationToken> {
        (savedSelection?.applicationTokens ?? []).union(picked)
    }
    /// Called only under the coordinator lock. Keeps dates already recorded.
    static func stampAdded(_ tokens: Set<ApplicationToken>, at date: Date) throws {
        try migrateSettings()
        guard let value = configuration else { throw SharedStoreError.invalidValue }
        let stamped = value.stampingAdded(tokens, at: date)
        if stamped.apps != value.apps { try saveConfiguration(stamped) }
    }
    /// Apps selected before Add/Remove count from the first launch that knows dates.
    /// Metadata only: never migrates legacy settings or touches enforcement.
    static func stampMissingAddedDates(at date: Date) throws {
        guard let value = configuration, let tokens = savedSelection?.applicationTokens else { return }
        let stamped = value.stampingAdded(tokens, at: date)
        if stamped.apps != value.apps { try saveConfiguration(stamped) }
    }
    /// Every app Slowth has seen through Screen Time, protected or not. Removed
    /// apps stay here so Choose apps can move them back with one tap.
    static let libraryKey = "groupedApps.library.v1"
    static var library: Set<ApplicationToken> {
        guard let data = AppGroup.defaults.data(forKey: libraryKey),
              let value = DecodeCache.shared.value(libraryKey, data, {
                  try? JSONDecoder().decode(FamilyActivitySelection.self, from: $0)
              }) else { return [] }
        return value.applicationTokens
    }
    static func remember(_ tokens: Set<ApplicationToken>) throws {
        let known = library
        guard !tokens.isSubset(of: known) else { return }
        var value = FamilyActivitySelection()
        value.applicationTokens = known.union(tokens)
        AppGroup.defaults.set(try JSONEncoder().encode(value), forKey: libraryKey)
        AppGroup.defaults.synchronize()
    }
    /// Known apps that are not protected now, in a stable order.
    static var availableTokens: [ApplicationToken] {
        sorted(library.subtracting(savedSelection?.applicationTokens ?? []))
    }
    /// Every category Slowth has seen, so a removed one moves back with one tap.
    static let categoryLibraryKey = "groupedApps.categoryLibrary.v1"
    static var categoryLibrary: Set<ActivityCategoryToken> {
        guard let data = AppGroup.defaults.data(forKey: categoryLibraryKey),
              let value = DecodeCache.shared.value(categoryLibraryKey, data, {
                  try? JSONDecoder().decode(FamilyActivitySelection.self, from: $0)
              }) else { return [] }
        return value.categoryTokens
    }
    static func rememberCategories(_ tokens: Set<ActivityCategoryToken>) throws {
        let known = categoryLibrary
        guard !tokens.isSubset(of: known) else { return }
        var value = FamilyActivitySelection(includeEntireCategory: false)
        value.categoryTokens = known.union(tokens)
        AppGroup.defaults.set(try JSONEncoder().encode(value), forKey: categoryLibraryKey)
        AppGroup.defaults.synchronize()
    }
    /// Known categories that are not protected now, in a stable order.
    static var availableCategories: [ActivityCategoryToken] {
        sorted(categoryLibrary.subtracting(savedSelection?.categoryTokens ?? []))
    }
    /// Drops a removed app's rules so re-adding it starts from safe defaults.
    static func forget(_ token: ApplicationToken) throws {
        if let value = configuration { try saveConfiguration(value.removing(token)) }
        let remaining = exceptions.filter { $0.token != token }
        if remaining.count != exceptions.count {
            AppGroup.defaults.set(try JSONEncoder().encode(remaining), forKey: exceptionsKey)
            AppGroup.defaults.synchronize()
        }
    }
    static var softTokens: Set<ApplicationToken> {
        let tokens = selection?.applicationTokens ?? []
        guard let value = configuration else { return tokens.intersection(softSelection?.applicationTokens ?? []) }
        let soft = Set(value.apps.lazy.filter { $0.soft && !$0.isWhole }.map(\.token))
        return tokens.intersection(soft)
    }
    /// Apps that stay closed during recording too.
    static var wholeTokens: Set<ApplicationToken> {
        guard let value = configuration else { return [] }
        return (selection?.applicationTokens ?? []).intersection(value.apps.lazy.filter(\.isWhole).map(\.token))
    }
    static var softSession: GroupedSoftSession<ApplicationToken>? {
        get {
            AppGroup.defaults.data(forKey: softSessionKey).flatMap {
                try? JSONDecoder().decode(GroupedSoftSession<ApplicationToken>.self, from: $0)
            }
        }
        set {
            AppGroup.defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: softSessionKey)
            AppGroup.defaults.synchronize()
        }
    }
    static var contentRules: GroupedContentRules {
        let categories = categoryConfiguration
        let categoryRules = (selection?.categoryTokens ?? []).map { categories.settings(for: $0) }
        guard let value = configuration else {
            let legacy = legacyContentRules
            return .init(shortVideos: legacy.shortVideos || categoryRules.contains { $0.shortVideos },
                         stories: legacy.stories || categoryRules.contains { $0.stories })
        }
        // A whole app has nothing to recognize: it isn't open during recording.
        let settings = (selection?.applicationTokens ?? []).map { value.settings(for: $0) }.filter { !$0.isWhole }
        return .init(shortVideos: settings.contains { $0.shortVideos } || categoryRules.contains { $0.shortVideos },
                     stories: settings.contains { $0.stories } || categoryRules.contains { $0.stories })
    }
    private static var legacyContentRules: GroupedContentRules {
        GroupedContentRules(
            shortVideos: AppGroup.defaults.object(forKey: "groupedApps.shortVideos.v1") as? Bool ?? true,
            stories: AppGroup.defaults.object(forKey: "groupedApps.stories.v1") as? Bool ?? true)
    }
    static func contentRuleKey(_ kind: GroupedContentRules.Kind) -> String {
        kind == .shortVideos ? "groupedApps.shortVideos.v1" : "groupedApps.stories.v1"
    }
    static func setContentBlocking(_ kind: GroupedContentRules.Kind, enabled: Bool) throws {
        let state = SharedStore.snapshot()
        if state.isStrictModeActive && !enabled { throw SharedStoreError.strictModeActive }
        let key = contentRuleKey(kind)
        AppGroup.defaults.set(enabled, forKey: key)
        AppGroup.defaults.synchronize()
    }
    static let exceptionsKey = "groupedApps.exceptions.v1"
    static var exceptions: [GroupedContentException<ApplicationToken>] {
        guard let data = AppGroup.defaults.data(forKey: exceptionsKey),
              let rules = DecodeCache.shared.value(exceptionsKey, data, {
                  try? JSONDecoder().decode([GroupedContentException<ApplicationToken>].self, from: $0)
              }) else { return [] }
        return rules
    }
    static func exception(for token: ApplicationToken) -> GroupedContentException<ApplicationToken> {
        exceptions.first { $0.token == token } ?? .init(token: token)
    }
    static func setException(_ rule: GroupedContentException<ApplicationToken>) throws {
        let state = SharedStore.snapshot()
        guard selection?.applicationTokens.contains(rule.token) == true else { throw SharedStoreError.invalidValue }
        let old = exception(for: rule.token)
        if state.isStrictModeActive && ((!old.allowShortVideos && rule.allowShortVideos) || (!old.allowStories && rule.allowStories)) {
            throw SharedStoreError.strictModeActive
        }
        var rules = exceptions.filter { $0.token != rule.token && selection?.applicationTokens.contains($0.token) == true }
        if rule.isException { rules.append(rule) }
        AppGroup.defaults.set(try JSONEncoder().encode(rules), forKey: exceptionsKey)
        AppGroup.defaults.synchronize()
    }
    static func blockedSelection(for kinds: Set<GroupedContentRules.Kind>) -> FamilyActivitySelection? {
        guard var selected = selection else { return nil }
        if let value = configuration {
            selected.applicationTokens = selected.applicationTokens.filter {
                let rule = value.settings(for: $0)
                return !rule.isWhole &&
                    ((rule.shortVideos && kinds.contains(.shortVideos)) || (rule.stories && kinds.contains(.stories)))
            }
        } else {
            selected.applicationTokens = legacyContentRules.blockedTokens(from: selected.applicationTokens, kinds: kinds, exceptions: exceptions)
        }
        let categories = categoryConfiguration
        selected.categoryTokens = selected.categoryTokens.filter {
            let rule = categories.settings(for: $0)
            return (rule.shortVideos && kinds.contains(.shortVideos)) || (rule.stories && kinds.contains(.stories))
        }
        return selected.applicationTokens.isEmpty && selected.categoryTokens.isEmpty ? nil : selected
    }
    static let key = "groupedApps.selection.v1"
    /// The shared list is what the Apps tab shows and protects; apps left in the
    /// older settings alone don't complete setup.
    static var isConfigured: Bool { isEnabled && selection != nil }
    static var isEnabled: Bool { AppGroup.defaults.bool(forKey: "groupedApps.enabled.v1") }
    static var data: Data? { AppGroup.defaults.data(forKey: key) }
    /// Single apps and whole categories. Categories are shielded as categories,
    /// so they don't count toward the system's 50-app limit.
    static var selection: FamilyActivitySelection? {
        guard let value = savedSelection,
              BlockingRules.supportsApplicationCount(value.applicationTokens.count),
              BlockingRules.supportsCategoryCount(value.categoryTokens.count) else { return nil }
        return value
    }
    /// A saved list over the limit isn't enforced (iOS would shield nothing), so
    /// the picker may replace it instead of only adding to it.
    static var exceedsLimit: Bool { savedSelection != nil && selection == nil }
    // Preserve older oversized lists for correction in the picker, but never
    // report them as a working protection configuration or silently truncate.
    private static var savedSelection: FamilyActivitySelection? {
        guard let data, let value = DecodeCache.shared.value(key, data, {
                  try? JSONDecoder().decode(FamilyActivitySelection.self, from: $0)
              }),
              !value.applicationTokens.isEmpty || !value.categoryTokens.isEmpty,
              value.webDomainTokens.isEmpty else { return nil }
        return value
    }
    // Categories stay categories: expanding them into apps would hit the
    // 50-app limit and miss apps installed later.
    /// A list over the limit is replaced, so it isn't preselected: its apps
    /// would keep the picker over the limit even after choosing categories.
    static var pickerSelection: FamilyActivitySelection {
        var value = FamilyActivitySelection(includeEntireCategory: false)
        value.applicationTokens = exceedsLimit ? [] : savedSelection?.applicationTokens ?? []
        value.categoryTokens = savedSelection?.categoryTokens ?? []
        return value
    }
    static var orderedCategories: [ActivityCategoryToken] {
        guard let data else { return [] }
        return DecodeCache.shared.value(key + ".orderedCategories", data) { _ in sorted(savedSelection?.categoryTokens ?? []) } ?? []
    }
    static func addingCategories(_ picked: Set<ActivityCategoryToken>) -> Set<ActivityCategoryToken> {
        (savedSelection?.categoryTokens ?? []).union(picked)
    }

    /// Rules per category; missing entries block both kinds, like a new app.
    static let categorySettingsKey = "groupedApps.categorySettings.v1"
    static var categoryConfiguration: AppBlockingConfiguration<ActivityCategoryToken> {
        guard let data = AppGroup.defaults.data(forKey: categorySettingsKey) else { return .init() }
        return DecodeCache.shared.value(categorySettingsKey, data, {
            try? JSONDecoder().decode(AppBlockingConfiguration<ActivityCategoryToken>.self, from: $0)
        }) ?? .init()
    }
    static func categorySettings(for token: ActivityCategoryToken) -> AppBlockingSettings<ActivityCategoryToken> {
        categoryConfiguration.settings(for: token)
    }
    private static func saveCategoryConfiguration(_ value: AppBlockingConfiguration<ActivityCategoryToken>) throws {
        AppGroup.defaults.set(try JSONEncoder().encode(value), forKey: categorySettingsKey)
        AppGroup.defaults.synchronize()
    }
    static func setCategorySettings(_ settings: AppBlockingSettings<ActivityCategoryToken>) throws {
        guard selection?.categoryTokens.contains(settings.token) == true else { throw SharedStoreError.invalidValue }
        var value = categoryConfiguration
        var settings = settings
        settings.soft = false
        settings.whole = nil
        if SharedStore.snapshot().isStrictModeActive && settings.weakens(value.settings(for: settings.token)) {
            throw SharedStoreError.strictModeActive
        }
        value.set(settings)
        try saveCategoryConfiguration(value)
    }
    static func stampCategoriesAdded(_ tokens: Set<ActivityCategoryToken>, at date: Date) throws {
        let value = categoryConfiguration
        let stamped = value.stampingAdded(tokens, at: date)
        if stamped.apps != value.apps { try saveCategoryConfiguration(stamped) }
    }
    static func categoryAddedDate(for token: ActivityCategoryToken) -> Date? { categoryConfiguration.settings(for: token).added }
    static func forgetCategory(_ token: ActivityCategoryToken) throws {
        try saveCategoryConfiguration(categoryConfiguration.removing(token))
    }
    static var orderedTokens: [ApplicationToken] {
        guard let data else { return [] }
        return DecodeCache.shared.value(key + ".ordered", data) { _ in sorted(savedSelection?.applicationTokens ?? []) } ?? []
    }
    /// Encodes each token once: encoding inside the comparator cost thousands
    /// of encodes per render with a few hundred apps.
    private static func sorted<Token: Hashable & Encodable>(_ tokens: Set<Token>) -> [Token] {
        let encoder = JSONEncoder()
        return tokens.map { (token: $0, key: (try? encoder.encode($0).base64EncodedString()) ?? "") }
            .sorted { $0.key < $1.key }
            .map(\.token)
    }
    static var softSelection: FamilyActivitySelection? {
        let state = SharedStore.snapshot()
        guard state.softYouTubeBlockingEnabled,
              let data = state.youtubeSelectionData,
              let value = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data),
              value.applicationTokens.count == 1,
              value.applicationTokens.isSubset(of: selection?.applicationTokens ?? []) else { return nil }
        return value
    }
    /// Lists of a few hundred apps are tens of KB of JSON, read on every
    /// render and for every app; decode them again only when the bytes change.
    private final class DecodeCache {
        static let shared = DecodeCache()
        private let lock = NSLock()
        private var entries: [String: (data: Data, value: Any?)] = [:]
        func value<T>(_ key: String, _ data: Data, _ decode: (Data) -> T?) -> T? {
            lock.lock()
            if let entry = entries[key], entry.data == data { lock.unlock(); return entry.value as? T }
            lock.unlock()
            let value = decode(data)
            lock.lock(); entries[key] = (data, value); lock.unlock()
            return value
        }
    }

    static func rememberReturn(token: ApplicationToken?, name: String?) {
        guard let token, let data = try? JSONEncoder().encode(token), let name else { return }
        let names = ["youtube": "youtube", "instagram": "instagram", "facebook": "facebook", "x": "x", "twitter": "x"]
        guard let target = names[name.lowercased()] else { return }
        var links = AppGroup.defaults.dictionary(forKey: "groupedApps.returnLinks") as? [String: String] ?? [:]
        links[data.base64EncodedString()] = target
        AppGroup.defaults.set(links, forKey: "groupedApps.returnLinks")
    }
    static func prepareReturn(token: ApplicationToken) {
        AppGroup.defaults.synchronize()
        let data = try? JSONEncoder().encode(token)
        let links = AppGroup.defaults.dictionary(forKey: "groupedApps.returnLinks") as? [String: String] ?? [:]
        let target = data.flatMap { links[$0.base64EncodedString()] }
        AppGroup.defaults.set(target, forKey: "groupedApps.returnTarget")
        AppGroup.defaults.synchronize()
    }
    static func clearReturn() {
        AppGroup.defaults.removeObject(forKey: "groupedApps.returnTarget")
        AppGroup.defaults.synchronize()
    }
    static var returnTarget: String? { AppGroup.defaults.string(forKey: "groupedApps.returnTarget") }
}
#endif
