import SwiftUI

extension WebBlockingLevel {
    var title: String {
        switch self {
        case .gentle: return String(localized: "Gentle", table: "WebApps")
        case .firm: return String(localized: "Firm", table: "WebApps")
        case .hard: return String(localized: "Hard", table: "WebApps")
        case .blocked: return String(localized: "Blocked", table: "WebApps")
        }
    }

    /// Orange where little is blocked, green as protection grows; red only for a fully blocked site.
    var color: Color {
        switch self {
        case .gentle: return SlowthAppearance.pause
        case .firm, .hard: return SlowthAppearance.sage
        case .blocked: return .red
        }
    }

    /// Bars filled out of four, so the scale reads the same on every site.
    var rank: Int { Self.allCases.firstIndex(of: self)! + 1 }

    func summary(for site: String) -> String {
        if self == .blocked { return String(localized: "The whole site is blocked.", table: "WebApps") }
        let flags = Self.flags(self, site: site)
        return SiteFeature.available(for: site).filter { flags.contains($0.rawValue) }
            .map { $0.shortTitle(for: site) }
            .formatted(.list(type: .and, width: .standard))
    }

    static func enabledFlags(_ settings: SiteBlockingSettings?, site: String) -> Set<String> {
        Set(SiteFeature.available(for: site).filter { settings?[$0] == true }.map(\.rawValue))
    }
}

extension WebBlockingLevel.Match {
    var chipTitle: String {
        switch self {
        case .off: return String(localized: "Off")
        case .level(let level): return level.title
        case .custom: return String(localized: "Custom", table: "WebApps")
        }
    }

    var chipColor: Color {
        switch self {
        case .off: return .secondary
        case .level(let level): return level.color
        case .custom: return SlowthAppearance.sage
        }
    }
}

/// One choice per site: a level from Gentle to Blocked, Custom for the old toggles, or Off.
@available(iOS 18.4, *)
struct WebAppBlockingSettings: View {
    @StateObject private var state = AppState()
    @Environment(\.dismiss) private var dismiss
    @AppStorage("webapps.levels-seen") private var levelsSeen = false
    @State private var pending: PendingChange?
    let service: WebAppService

    private var site: String { service.id }
    private var enabled: Set<String> { WebBlockingLevel.enabledFlags(state.snapshot.toggles[site], site: site) }
    private var current: WebBlockingLevel.Match { WebBlockingLevel.match(enabled: enabled, site: site) }
    private var strict: Bool { state.snapshot.isStrictModeActive }
    private var resting: Bool { state.groupSelectionRestSeconds > 0 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(String(localized: "Blocking level", table: "WebApps"))
                        .font(.footnote)
                        .textCase(.uppercase)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                    ForEach(WebBlockingLevel.levels(for: site)) { level in
                        levelRow(level)
                    }
                    NavigationLink {
                        WebAppCustomSettings(state: state, service: service)
                    } label: {
                        customRow
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("webapps.level.custom")
                    offRow
                    Text(String(localized: "In Strict mode you can only move to a harder level. Custom opens every option, starting from your current choice.", table: "WebApps"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .fixedSize(horizontal: false, vertical: true)
                    Link(destination: service.shortcutURL) {
                        Label(String(localized: "Add to Home Screen", table: "WebApps"), systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            .padding(.horizontal, 16)
                            .background(SlowthAppearance.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .padding(.top, 6)
                    .accessibilityIdentifier("webapps.shortcut." + service.id)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 20)
                .disabled(resting)
            }
            .background(SlowthAppearance.background)
            .onAppear {
                state.reload()
                levelsSeen = true
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 8) {
                        Image(service.icon)
                            .resizable().renderingMode(.original).scaledToFit()
                            .frame(width: 24, height: 24)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .accessibilityHidden(true)
                        Text(service.title).font(.headline)
                    }
                    .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Done")) { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .alert(String(localized: "Heads up"), isPresented: Binding(
                get: { state.lastError != nil },
                set: { if !$0 { state.lastError = nil } }
            )) {
                Button(String(localized: "OK"), role: .cancel) { state.lastError = nil }
            } message: { Text(state.lastError ?? "") }
            .sheet(item: $pending) { change in
                WebLevelSofteningSheet(service: service, turningOff: change.target == nil) {
                    apply(change.changes)
                    pending = nil
                }
                .tint(SlowthAppearance.sage)
            }
        }
        .tint(SlowthAppearance.sage)
        .presentationDetents([.large])
    }

    // MARK: Rows

    private func levelRow(_ level: WebBlockingLevel) -> some View {
        let selected = current == .level(level)
        return Button { choose(level) } label: {
            HStack(alignment: .top, spacing: 12) {
                radio(selected)
                VStack(alignment: .leading, spacing: 2) {
                    Text(level.title).font(.body.weight(.semibold))
                    Text(level.summary(for: site))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                bars(level).padding(.top, 5)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(SlowthAppearance.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(selected ? SlowthAppearance.sage : .clear, lineWidth: 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!allowed(level))
        .opacity(allowed(level) || selected ? 1 : 0.45)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("webapps.level." + level.rawValue)
    }

    private var customRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "slider.horizontal.3")
                .font(.title3)
                .foregroundStyle(SlowthAppearance.sage)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(String(localized: "Custom", table: "WebApps")).font(.body.weight(.semibold))
                Text(String(localized: "Pick each option yourself.", table: "WebApps"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SlowthAppearance.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(current == .custom ? SlowthAppearance.sage : .clear, lineWidth: 2)
        }
        .contentShape(Rectangle())
    }

    /// Set apart under a dashed outline, so Gentle → Blocked reads as one rising scale.
    private var offRow: some View {
        let selected = current == .off
        return Button { choose(nil) } label: {
            HStack(spacing: 12) {
                radio(selected)
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Off")).font(.body.weight(.semibold)).foregroundStyle(.secondary)
                    Text(String(localized: "Slowth doesn't change this site. Asks you to wait 5 s.", table: "WebApps"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color(uiColor: .systemGray3), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(selected || strict)
        .opacity(strict && !selected ? 0.45 : 1)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("webapps.level.off")
    }

    private func radio(_ selected: Bool) -> some View {
        Circle()
            .strokeBorder(selected ? SlowthAppearance.sage : Color(uiColor: .systemGray3), lineWidth: 2)
            .background(Circle().inset(by: 5).fill(selected ? SlowthAppearance.sage : .clear))
            .frame(width: 22, height: 22)
            .padding(.top, 1)
            .accessibilityHidden(true)
    }

    private func bars(_ level: WebBlockingLevel) -> some View {
        HStack(spacing: 3) {
            ForEach(1...WebBlockingLevel.allCases.count, id: \.self) { index in
                RoundedRectangle(cornerRadius: 2)
                    .fill(index <= level.rank ? level.color : Color(uiColor: .systemGray5))
                    .frame(width: 6, height: 14)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Changes

    private func changes(to target: WebBlockingLevel?) -> [WebBlockingLevel.Change] {
        WebBlockingLevel.changes(from: enabled, to: target, site: site,
                                 available: SiteFeature.available(for: site).map(\.rawValue))
    }

    /// Strict mode only moves up, and never to whole-site blocking (SharedStore refuses both).
    private func allowed(_ level: WebBlockingLevel) -> Bool {
        guard strict else { return true }
        let changes = changes(to: level)
        return !WebBlockingLevel.weakens(changes) && !changes.contains { $0.flag == "all" && $0.on }
    }

    private func choose(_ target: WebBlockingLevel?) {
        if target.map({ current == .level($0) }) ?? (current == .off) { return }
        let changes = changes(to: target)
        guard !changes.isEmpty else { return }
        if WebBlockingLevel.weakens(changes) {
            pending = PendingChange(target: target, changes: changes)
        } else {
            apply(changes)
        }
    }

    private func apply(_ changes: [WebBlockingLevel.Change]) {
        state.lastError = nil
        for change in changes {
            guard let feature = SiteFeature(rawValue: change.flag) else { continue }
            state.setSetting(feature, enabled: change.on, for: site)
            if state.lastError != nil { break }
        }
    }

    private struct PendingChange: Identifiable {
        let target: WebBlockingLevel?
        let changes: [WebBlockingLevel.Change]
        var id: String { target?.rawValue ?? "off" }
    }
}

/// The previous per-option toggles, kept as the Custom level.
@available(iOS 18.4, *)
private struct WebAppCustomSettings: View {
    @ObservedObject var state: AppState
    let service: WebAppService

    var body: some View {
        Form {
            SafariSiteSettingsSections(state: state, expandedService: .constant(nil), onlySite: service.id)
                .disabled(state.groupSelectionRestSeconds > 0)
                .listRowBackground(SlowthAppearance.card)
        }
        .scrollContentBackground(.hidden)
        .background(SlowthAppearance.background)
        .navigationTitle(String(localized: "Custom", table: "WebApps"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Making a site less strict waits five seconds, like removing a protected app.
private struct WebLevelSofteningSheet: View {
    static let waitSeconds: TimeInterval = 5

    let service: WebAppService
    let turningOff: Bool
    let onConfirm: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var started = Date()

    var body: some View {
        VStack(spacing: 22) {
            Image(service.icon)
                .resizable().renderingMode(.original).scaledToFit()
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(String(format: turningOff
                            ? String(localized: "Turn off %@ blocking?", table: "WebApps")
                            : String(localized: "Make %@ less strict?", table: "WebApps"), service.title))
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(String(format: String(localized: "Take a breath. The button unlocks in %d seconds.", table: "Interface"),
                            Int(Self.waitSeconds)))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)

            TimelineView(.periodic(from: started, by: 0.05)) { context in
                let elapsed = min(context.date.timeIntervalSince(started), Self.waitSeconds)
                let remaining = max(0, Int(ceil(Self.waitSeconds - elapsed)))
                VStack(spacing: 10) {
                    Button { dismiss() } label: {
                        Text(String(localized: "Keep blocking", table: "WebApps"))
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .foregroundStyle(.white)
                            .background(SlowthAppearance.sage, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("webapps.soften.keep")

                    Button(action: onConfirm) {
                        Text(remaining > 0
                             ? String(format: String(localized: "Continue in %d s", table: "WebApps"), remaining)
                             : String(localized: "Continue", table: "WebApps"))
                            .font(.body.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(remaining > 0 ? Color.secondary : Color.red)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background {
                                GeometryReader { proxy in
                                    ZStack(alignment: .leading) {
                                        Color(uiColor: .tertiarySystemFill)
                                        Color(uiColor: .systemFill)
                                            .frame(width: proxy.size.width * elapsed / Self.waitSeconds)
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                    }
                    .buttonStyle(.plain)
                    .disabled(remaining > 0)
                    .accessibilityIdentifier("webapps.soften.confirm")
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 28)
        .padding(.bottom, 12)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .onChange(of: scenePhase) { phase in
            // Leaving to think it over restarts the pause.
            if phase != .active { started = Date() }
        }
    }
}

/// Opening a site whose blocking is Off asks first: turning blocking on is the
/// primary answer, and opening it unblocked waits a few seconds.
@MainActor
final class WebAppOpenGate: ObservableObject {
    static let shared = WebAppOpenGate()

    struct Request: Identifiable {
        let service: WebAppService
        let url: URL?
        var id: WebAppService { service }
    }

    @Published var request: Request?

    private init() {
        #if DEBUG && targetEnvironment(simulator)
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--preview-unblocked-prompt"), arguments.indices.contains(index + 1),
           let service = WebAppService(rawValue: arguments[index + 1]) {
            request = Request(service: service, url: nil)
        }
        #endif
    }

    /// The site to open once the prompt has finished dismissing; swiping it away opens nothing.
    private var decided: Request?

    func decide(_ request: Request) {
        decided = request
        self.request = nil
    }

    func finish() {
        guard let decided else { return }
        self.decided = nil
        proceed(decided.service, url: decided.url)
    }

    static func isUnblocked(_ service: WebAppService) -> Bool {
        let toggles = SharedStore.snapshot().toggles[service.id]
        return WebBlockingLevel.match(enabled: WebBlockingLevel.enabledFlags(toggles, site: service.id), site: service.id) == .off
    }

    /// Returns false when a link is not a catalog site.
    @discardableResult
    func open(_ service: WebAppService, url: URL? = nil) -> Bool {
        let router = WebAppsRouter.shared
        // Inside an open web app the root can't present a sheet; the user is already browsing.
        if router.service == nil && Self.isUnblocked(service) {
            request = Request(service: service, url: url)
            return true
        }
        return proceed(service, url: url)
    }

    @discardableResult
    func proceed(_ service: WebAppService, url: URL?) -> Bool {
        if let url { return WebAppsRouter.shared.openWebsite(url) }
        WebAppsRouter.shared.open(service)
        return true
    }

    func turnOnBlocking(_ service: WebAppService) {
        let site = service.id
        let enabled = WebBlockingLevel.enabledFlags(SharedStore.snapshot().toggles[site], site: site)
        for change in WebBlockingLevel.changes(from: enabled, to: .gentle, site: site,
                                               available: SiteFeature.available(for: site).map(\.rawValue)) {
            guard let feature = SiteFeature(rawValue: change.flag) else { continue }
            _ = try? SharedStore.setToggle(site: site, feature: feature, enabled: change.on)
        }
    }
}

struct WebAppUnblockedPrompt: View {
    static let waitSeconds: TimeInterval = 3

    let request: WebAppOpenGate.Request
    let onTurnOn: () -> Void
    let onContinue: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var started = Date()

    var body: some View {
        VStack(spacing: 22) {
            Image(request.service.icon)
                .resizable().renderingMode(.original).scaledToFit()
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(String(format: String(localized: "Open %@ without blocking?", table: "WebApps"), request.service.title))
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(String(format: String(localized: "Blocking is off for %@, so nothing will be hidden. Is this what you came for?", table: "WebApps"),
                            request.service.title))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)

            TimelineView(.periodic(from: started, by: 0.05)) { context in
                let elapsed = min(context.date.timeIntervalSince(started), Self.waitSeconds)
                let remaining = max(0, Int(ceil(Self.waitSeconds - elapsed)))
                VStack(spacing: 10) {
                    Button(action: onTurnOn) {
                        Text(String(localized: "Turn on blocking", table: "WebApps"))
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .foregroundStyle(.white)
                            .background(SlowthAppearance.sage, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("webapps.unblocked.turnOn")

                    Button(action: onContinue) {
                        Text(remaining > 0
                             ? String(format: String(localized: "Continue in %d s", table: "WebApps"), remaining)
                             : String(localized: "Continue", table: "WebApps"))
                            .font(.body.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background {
                                GeometryReader { proxy in
                                    ZStack(alignment: .leading) {
                                        Color(uiColor: .tertiarySystemFill)
                                        Color(uiColor: .systemFill)
                                            .frame(width: proxy.size.width * elapsed / Self.waitSeconds)
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                    }
                    .buttonStyle(.plain)
                    .disabled(remaining > 0)
                    .accessibilityIdentifier("webapps.unblocked.continue")
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 28)
        .padding(.bottom, 12)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .onChange(of: scenePhase) { phase in
            if phase != .active { started = Date() }
        }
    }
}
