// Exercise production persisted-selection handling without Apple's token APIs.
import Foundation

typealias ApplicationToken = String
typealias ActivityCategoryToken = String
struct FamilyActivitySelection: Codable {
    var includeEntireCategory = false
    var applicationTokens = Set<String>()
    var categoryTokens = Set<String>()
    var webDomainTokens = Set<String>()
}
enum AppGroup {
    static let identifier = "slowth.grouped-selection.tests." + UUID().uuidString
    static let defaults = UserDefaults(suiteName: identifier)!
}
enum SharedStoreError: Error { case invalidValue, strictModeActive }
enum SharedStore {
    struct State {
        var isStrictModeActive = false
        var softYouTubeBlockingEnabled = false
        var youtubeSelectionData: Data?
    }
    static func snapshot() -> State { State() }
}

@main enum GroupedSelectionChecks {
    static func main() throws {
        defer { AppGroup.defaults.removePersistentDomain(forName: AppGroup.identifier) }
        for count in [0, 1, 49, 50, 51, 171] {
            let tokens = Set((0..<count).map { "app-\($0)" })
            let saved = FamilyActivitySelection(applicationTokens: tokens)
            let data = try JSONEncoder().encode(saved)
            AppGroup.defaults.set(data, forKey: GroupedApps.key)
            assert((GroupedApps.selection != nil) == (count > 0 && count <= 50))
            assert(!GroupedApps.pickerSelection.includeEntireCategory, "Categories stay categories")
            assert(GroupedApps.exceedsLimit == (count > 50))
            assert(GroupedApps.pickerSelection.applicationTokens == (count > 50 ? [] : tokens),
                   "A list over the limit is replaced, so the picker starts without it")
            assert(Set(GroupedApps.orderedTokens) == tokens)
            assert(GroupedApps.data == data, "Readiness checks must never rewrite a saved selection")
        }
        // A legacy selection can be corrected after relaunch, with its explicit
        // app preferences retained by migration and its supported subset usable.
        try GroupedApps.migrateSettings()
        assert(GroupedApps.configuration?.apps.count == 171)
        let corrected = FamilyActivitySelection(applicationTokens: ["app-0", "app-170"])
        AppGroup.defaults.set(try JSONEncoder().encode(corrected), forKey: GroupedApps.key)
        assert(GroupedApps.selection?.applicationTokens == corrected.applicationTokens)
        // The picker only adds: unchecked apps stay, new ones get a date once.
        let picked: Set<String> = ["app-170", "new"]
        assert(GroupedApps.adding(picked) == ["app-0", "app-170", "new"])
        AppGroup.defaults.set(try JSONEncoder().encode(FamilyActivitySelection(applicationTokens: GroupedApps.adding(picked))),
                              forKey: GroupedApps.key)
        let day = Date(timeIntervalSince1970: 86_400)
        try GroupedApps.stampAdded(["new"], at: day)
        assert(GroupedApps.addedDate(for: "new") == day && GroupedApps.addedDate(for: "app-0") == nil)
        try GroupedApps.stampMissingAddedDates(at: day.addingTimeInterval(60))
        assert(GroupedApps.configuration != nil, "Stamping needs migrated settings and never creates them")
        assert(GroupedApps.addedDate(for: "new") == day)
        assert(GroupedApps.addedDate(for: "app-0") == day.addingTimeInterval(60))
        // Known apps outside the list are offered by Choose apps, protected ones are not.
        try GroupedApps.remember(["new", "app-0"])
        assert(GroupedApps.availableTokens.isEmpty)
        // Removing forgets the app's rules; re-adding starts from safe defaults.
        try GroupedApps.setSettings(.init(token: "new", shortVideos: false, added: day))
        try GroupedApps.forget("new")
        assert(GroupedApps.settings(for: "new").shortVideos && GroupedApps.addedDate(for: "new") == nil)
        AppGroup.defaults.set(try JSONEncoder().encode(FamilyActivitySelection(applicationTokens: ["app-0", "app-170"])),
                              forKey: GroupedApps.key)
        assert(GroupedApps.availableTokens == ["new"], "A removed app waits in Choose apps")
        try GroupedApps.remember(["new"])
        assert(GroupedApps.library == ["new", "app-0"], "Remembering is idempotent")
        AppGroup.defaults.set(try JSONEncoder().encode(FamilyActivitySelection()), forKey: GroupedApps.key)
        assert(GroupedApps.selection == nil, "Removing the last app leaves nothing to enforce")
        // Apps closed during recording too: never soft, nothing to recognize in them.
        AppGroup.defaults.set(try JSONEncoder().encode(FamilyActivitySelection(applicationTokens: ["app-0", "app-170"])),
                              forKey: GroupedApps.key)
        try GroupedApps.setSettings(.init(token: "app-0", soft: true, whole: true))
        try GroupedApps.setSettings(.init(token: "app-170", stories: false))
        assert(GroupedApps.wholeTokens == ["app-0"] && GroupedApps.softTokens.isEmpty)
        assert(GroupedApps.contentRules == .init(shortVideos: true, stories: false))
        assert(GroupedApps.blockedSelection(for: [.shortVideos])?.applicationTokens == ["app-170"])
        assert(GroupedApps.blockedSelection(for: [.stories]) == nil)
        AppGroup.defaults.set(try JSONEncoder().encode(FamilyActivitySelection(applicationTokens: ["app-170"])), forKey: GroupedApps.key)
        assert(GroupedApps.wholeTokens.isEmpty, "Only apps in the list")
        // Taking over older rules isn't loosening them, so Strict mode allows it.
        try GroupedApps.adoptLegacy([.init(token: "old", stories: false, whole: true)])
        assert(GroupedApps.settings(for: "old") == .init(token: "old", stories: false, whole: true))
        assert(GroupedApps.settings(for: "app-170").stories == false, "Other rules stay")
        assert(!GroupedApps.isConfigured, "Setup needs the shared list to be in use")
        AppGroup.defaults.set(true, forKey: "groupedApps.enabled.v1")
        assert(GroupedApps.isConfigured)
        AppGroup.defaults.removeObject(forKey: "groupedApps.enabled.v1")
        // Whole categories are stored and shielded as categories, outside the 50-app limit.
        var categories = FamilyActivitySelection()
        categories.categoryTokens = ["social", "games"]
        AppGroup.defaults.set(try JSONEncoder().encode(categories), forKey: GroupedApps.key)
        assert(GroupedApps.selection?.categoryTokens == ["social", "games"], "Categories alone are a working list")
        assert(!GroupedApps.exceedsLimit)
        assert(!GroupedApps.pickerSelection.includeEntireCategory, "The picker must return categories, not expanded apps")
        assert(GroupedApps.pickerSelection.categoryTokens == ["social", "games"])
        assert(Set(GroupedApps.orderedCategories) == ["social", "games"])
        assert(GroupedApps.addingCategories(["video"]) == ["social", "games", "video"], "Categories are add-only too")
        let rules = GroupedApps.contentRules
        assert(rules.shortVideos && rules.stories, "A new category blocks both kinds of content")
        assert(GroupedApps.blockedSelection(for: [.stories])?.categoryTokens == ["social", "games"])
        try GroupedApps.setCategorySettings(.init(token: "games", stories: false, soft: true))
        assert(!GroupedApps.categorySettings(for: "games").soft, "Categories never use soft blocking")
        assert(GroupedApps.blockedSelection(for: [.stories])?.categoryTokens == ["social"])
        assert(GroupedApps.blockedSelection(for: [.shortVideos])?.categoryTokens == ["social", "games"])
        try GroupedApps.stampCategoriesAdded(["social"], at: Date(timeIntervalSince1970: 5))
        assert(GroupedApps.categoryAddedDate(for: "social") == Date(timeIntervalSince1970: 5))
        try GroupedApps.forgetCategory("games")
        assert(GroupedApps.categorySettings(for: "games").stories, "A removed category starts from safe defaults")
        // Single apps over the limit: nothing is enforced, and the picker may replace the list.
        var mixed = categories
        mixed.applicationTokens = Set((0..<51).map { "app-\($0)" })
        AppGroup.defaults.set(try JSONEncoder().encode(mixed), forKey: GroupedApps.key)
        assert(GroupedApps.selection == nil && GroupedApps.exceedsLimit)
        mixed.applicationTokens.remove("app-0")
        AppGroup.defaults.set(try JSONEncoder().encode(mixed), forKey: GroupedApps.key)
        assert(GroupedApps.selection != nil && !GroupedApps.exceedsLimit, "50 apps plus categories is enforceable")
        print("PASS: whole categories, per-category rules, mixed lists, limit only for single apps")

        AppGroup.defaults.removeObject(forKey: GroupedApps.categoryLibraryKey)
        try GroupedApps.rememberCategories(["social", "games"])
        try GroupedApps.rememberCategories(["social"])
        assert(GroupedApps.categoryLibrary == ["social", "games"], "Remembering categories is idempotent")
        var saved = FamilyActivitySelection(includeEntireCategory: false)
        saved.applicationTokens = ["app-1"]
        saved.categoryTokens = ["social"]
        AppGroup.defaults.set(try JSONEncoder().encode(saved), forKey: GroupedApps.key)
        assert(GroupedApps.availableCategories == ["games"], "Only categories outside the list are offered back")
        print("PASS: removed categories come back from Choose apps")
        print("PASS: 50-app boundary, oversized persisted lists remain editable, correction restores readiness, add-only union, added dates, removal")
    }
}
