import AppIntents
import SwiftUI
import WidgetKit

private struct BroadcastEntry: TimelineEntry {
    let date = Date()
    let color: WidgetColor
    let active: Bool

    static func current(_ color: WidgetColor) -> Self {
        Self(color: color, active: AppGroup.defaults.bool(forKey: BroadcastShortcut.activeKey))
    }

    static let placeholder = Self(color: .automatic, active: false)
}

private struct LegacyBroadcastProvider: TimelineProvider {
    func placeholder(in context: Context) -> BroadcastEntry { .placeholder }
    func getSnapshot(in context: Context, completion: @escaping (BroadcastEntry) -> Void) {
        completion(.current(.automatic))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<BroadcastEntry>) -> Void) {
        completion(Timeline(entries: [.current(.automatic)], policy: .never))
    }
}

struct LegacyBroadcastWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: BroadcastShortcut.widgetKind, provider: LegacyBroadcastProvider()) {
            BroadcastTile(entry: $0)
        }.broadcastOptions()
    }
}

@available(iOS 17, *)
struct BroadcastConfiguration: WidgetConfigurationIntent {
    static let title = LocalizedStringResource("Screen recording", table: "HomeWidgets")
    @Parameter(title: LocalizedStringResource("Color", table: "HomeWidgets"), default: .automatic)
    var color: WidgetColor
}

@available(iOS 17, *)
struct RefreshBroadcastWidgetIntent: AppIntent {
    static let title = LocalizedStringResource("Screen recording", table: "HomeWidgets")
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult { .result() }
}

@available(iOS 17, *)
private struct BroadcastProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> BroadcastEntry { .placeholder }
    func snapshot(for configuration: BroadcastConfiguration, in context: Context) async -> BroadcastEntry {
        .current(configuration.color)
    }
    func timeline(for configuration: BroadcastConfiguration, in context: Context) async -> Timeline<BroadcastEntry> {
        Timeline(entries: [.current(configuration.color)], policy: .never)
    }
}

@available(iOS 17, *)
struct BroadcastWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: BroadcastShortcut.widgetKind, intent: BroadcastConfiguration.self,
                               provider: BroadcastProvider()) { BroadcastTile(entry: $0) }
            .broadcastOptions()
    }
}

private extension WidgetConfiguration {
    func broadcastOptions() -> some WidgetConfiguration {
        configurationDisplayName(Text("Screen recording", tableName: "HomeWidgets"))
            .description(Text("Open the screen broadcast controls in Slowth.", tableName: "HomeWidgets"))
            .supportedFamilies([.systemSmall])
    }
}

private struct BroadcastTile: View {
    let entry: BroadcastEntry
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if #available(iOS 17, *) {
            if entry.active {
                // Monitoring is already on: swallow the tap instead of opening Slowth.
                // Running the intent also reloads the widget, fixing a stale state.
                Button(intent: RefreshBroadcastWidgetIntent()) { content }
                    .buttonStyle(.plain)
                    .containerBackground(for: .widget) { background }
            } else {
                content.containerBackground(for: .widget) { background }
                    .widgetURL(BroadcastShortcut.url)
            }
        } else {
            content.padding(16).background(background).widgetURL(BroadcastShortcut.url)
        }
    }

    private var background: Color { scheme == .dark ? entry.color.ink : entry.color.paper }
    private var foreground: Color { scheme == .dark ? entry.color.paper : entry.color.ink }

    private var content: some View {
        GeometryReader { geometry in
            let size = min(geometry.size.height * 0.51, geometry.size.width * 0.55)
            VStack(alignment: .leading, spacing: 2) {
                MonitoringRing(size: size, accent: foreground, active: entry.active, filled: entry.active) {
                    Image(systemName: entry.active ? "shield.fill" : "power")
                        .font(.system(size: size * 0.25, weight: .semibold))
                        .foregroundStyle(entry.active ? background : foreground)
                }
                .widgetAccentable()
                Spacer(minLength: 0)
                Text("Monitoring", tableName: "HomeWidgets").font(.headline)
                Text(entry.active ? "Recording on" : "Recording off", tableName: "HomeWidgets")
                    .font(.subheadline)
            }
            .lineLimit(1).minimumScaleFactor(0.65)
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.active ? Text("Monitoring", tableName: "HomeWidgets")
                            : Text("Open screen broadcast controls", tableName: "HomeWidgets"))
        .accessibilityValue(Text(entry.active ? "Recording on" : "Recording off", tableName: "HomeWidgets"))
    }
}
