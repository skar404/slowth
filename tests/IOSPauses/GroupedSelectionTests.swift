// Exercise production persisted-selection handling without Apple's token APIs.
import Foundation

typealias ApplicationToken = String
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
            assert(GroupedApps.pickerSelection.includeEntireCategory)
            assert(GroupedApps.pickerSelection.applicationTokens == tokens,
                   "Oversized legacy lists must remain editable without dropping apps")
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
        print("PASS: 50-app boundary, oversized persisted lists remain editable, correction restores readiness, add-only union, added dates, removal")
    }
}
