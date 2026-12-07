import AppIntents
import WidgetKit

@available(iOS 18.4, *)
extension WebAppService: AppEnum {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("Site", table: "HomeWidgets"))
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .instagram: "Instagram", .youtube: "YouTube", .reddit: "Reddit", .threads: "Threads",
        .facebook: "Facebook", .tiktok: "TikTok", .x: "X", .linkedin: "LinkedIn"
    ]
}

@available(iOS 18.4, *)
protocol WebWidgetConfiguration: WidgetConfigurationIntent {
    var services: [WebAppService] { get }
    var color: WidgetColor { get }
}

@available(iOS 18.4, *)
struct SingleWebAppConfiguration: WebWidgetConfiguration {
    static let title = LocalizedStringResource("Site", table: "HomeWidgets")
    @Parameter(title: LocalizedStringResource("Site", table: "HomeWidgets"), default: .instagram)
    var service: WebAppService

    @Parameter(title: LocalizedStringResource("Color", table: "HomeWidgets"), default: .automatic)
    var color: WidgetColor

    var services: [WebAppService] { [service] }
}

@available(iOS 18.4, *)
struct FourWebAppsConfiguration: WebWidgetConfiguration {
    static let title = LocalizedStringResource("Sites", table: "HomeWidgets")
    @Parameter(title: LocalizedStringResource("Site 1", table: "HomeWidgets"), default: .instagram)
    var first: WebAppService
    @Parameter(title: LocalizedStringResource("Site 2", table: "HomeWidgets"), default: .youtube)
    var second: WebAppService
    @Parameter(title: LocalizedStringResource("Site 3", table: "HomeWidgets"), default: .reddit)
    var third: WebAppService
    @Parameter(title: LocalizedStringResource("Site 4", table: "HomeWidgets"), default: .threads)
    var fourth: WebAppService

    @Parameter(title: LocalizedStringResource("Color", table: "HomeWidgets"), default: .automatic)
    var color: WidgetColor

    var services: [WebAppService] { [first, second, third, fourth] }
}

struct WebWidgetEntry: TimelineEntry {
    let date = Date()
    let services: [WebAppService]
    let color: WidgetColor
}

@available(iOS 18.4, *)
struct WebWidgetProvider<Intent: WebWidgetConfiguration>: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WebWidgetEntry {
        WebWidgetEntry(services: Intent().services, color: .automatic)
    }
    func snapshot(for configuration: Intent, in context: Context) async -> WebWidgetEntry {
        WebWidgetEntry(services: configuration.services, color: configuration.color)
    }
    func timeline(for configuration: Intent, in context: Context) async -> Timeline<WebWidgetEntry> {
        Timeline(entries: [WebWidgetEntry(services: configuration.services, color: configuration.color)], policy: .never)
    }
}
