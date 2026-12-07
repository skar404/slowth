import SwiftUI
import WidgetKit

@available(iOS 18.4, *)
private struct ServiceIcon: View {
    let service: WebAppService
    let size: CGFloat
    var body: some View {
        Image(service.icon)
            .resizable()
            .widgetAccentedRenderingMode(.desaturated)
            .aspectRatio(contentMode: .fill)
            .frame(width: size, height: size)
            .clipShape(.rect(cornerRadius: size * 0.23))
            .accessibilityHidden(true)
    }
}

@available(iOS 18.4, *)
private struct SingleWebAppTile: View {
    let service: WebAppService
    let color: WidgetColor
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        GeometryReader { geometry in
            VStack(alignment: .leading, spacing: 1) {
                Spacer(minLength: 0)
                ServiceIcon(service: service, size: geometry.size.height * 0.47)
                Spacer(minLength: 2)
                Text(verbatim: service.title).font(.headline)
                Text("In Slowth", tableName: "HomeWidgets").font(.subheadline).foregroundStyle(.secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.65)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Open \(service.title) in Slowth", tableName: "HomeWidgets"))
        .widgetURL(service.deepLink)
        .containerBackground(for: .widget) {
            if color == .automatic {
                scheme == .dark ? Color(white: 0.12) : Color(red: 0.99, green: 0.97, blue: 0.94)
            } else { scheme == .dark ? color.ink : color.paper }
        }
    }
}

@available(iOS 18.4, *)
struct SingleWebAppWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "SlowthWebApp", intent: SingleWebAppConfiguration.self,
                               provider: WebWidgetProvider<SingleWebAppConfiguration>()) { entry in
            SingleWebAppTile(service: entry.services[0], color: entry.color)
        }
        .configurationDisplayName(Text("Site", tableName: "HomeWidgets"))
        .description(Text("Open a service in Slowth.", tableName: "HomeWidgets"))
        .supportedFamilies([.systemSmall])
    }
}

@available(iOS 18.4, *)
struct WebAppsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "SlowthWebApps", intent: FourWebAppsConfiguration.self,
                               provider: WebWidgetProvider<FourWebAppsConfiguration>()) { entry in
            WebAppsTile(services: entry.services, color: entry.color)
        }
        .configurationDisplayName(Text("Sites", tableName: "HomeWidgets"))
        .description(Text("Open your choice of four services in Slowth.", tableName: "HomeWidgets"))
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

@available(iOS 18.4, *)
private struct WebAppsTile: View {
    let services: [WebAppService]
    let color: WidgetColor
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.widgetContentMargins) private var margins
    var body: some View {
        // Content margins are disabled so the four links tile the whole widget:
        // any tap, including the header and edges, opens a site, never bare Slowth.
        HStack(spacing: 0) {
            ForEach(services.indices, id: \.self) { index in
                let service = services[index]
                Link(destination: service.deepLink) {
                    VStack(spacing: 4) {
                        ServiceIcon(service: service, size: 46)
                        Text(verbatim: service.title)
                            .font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .padding(.horizontal, 2)
                    .padding(.top, margins.top + 22)
                    .padding(.bottom, margins.bottom)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(Text("Open \(service.title) in Slowth", tableName: "HomeWidgets"))
            }
        }
        .overlay(alignment: .topLeading) {
            Text("Sites", tableName: "HomeWidgets")
                .font(.headline).lineLimit(1).minimumScaleFactor(0.65)
                .padding(.leading, margins.leading)
                .padding(.top, margins.top)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .foregroundStyle(mode == .fullColor ? Color(red: 0.99, green: 0.97, blue: 0.90) : .primary)
        .containerBackground(for: .widget) {
            color == .automatic ? Color(red: 0.08, green: 0.21, blue: 0.12) : color.ink
        }
    }
}
