import SwiftUI

extension WebBlockingLevel {
    var title: String {
        switch self {
        case .standard: return String(localized: "Standard", table: "WebApps")
        case .strict: return String(localized: "Strict", table: "WebApps")
        case .blackout: return String(localized: "Blackout", table: "WebApps")
        }
    }

    /// Green for Standard, orange for Strict, red only for a fully blocked site.
    var color: Color {
        switch self {
        case .standard: return SlowthAppearance.sage
        case .strict: return SlowthAppearance.pause
        case .blackout: return .red
        }
    }

    var detail: String {
        switch self {
        case .standard: return String(localized: "Hides the endless parts, keeps the rest.", table: "WebApps")
        case .strict: return String(localized: "Also hides feeds, suggestions and Stories.", table: "WebApps")
        case .blackout: return String(localized: "The whole site is blocked.", table: "WebApps")
        }
    }

    /// What this mode hides on a site, one line each.
    func items(for site: String) -> [String] {
        let flags = Self.flags(self, site: site)
        return SiteFeature.available(for: site).filter { $0 != .all && flags.contains($0.rawValue) }
            .map { $0.shortTitle(for: site) }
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

/// Three bars that fill up with the mode: Standard one, Strict two, Blackout all three.
struct WebLevelBars: View {
    let level: WebBlockingLevel

    var body: some View {
        HStack(spacing: 3) {
            ForEach(WebBlockingLevel.allCases) { step in
                RoundedRectangle(cornerRadius: 2)
                    .fill(step.rank <= level.rank ? level.color : Color(uiColor: .systemGray5))
                    .frame(width: 6, height: 14)
            }
        }
        .accessibilityHidden(true)
    }
}

/// One mode per site: Standard, Strict, Blackout, or Custom for each option (and Off).
/// The chosen mode opens up to show what it hides; nothing changes until Done.
@available(iOS 18.4, *)
struct WebAppBlockingSettings: View {
    @StateObject private var state = AppState()
    @Environment(\.dismiss) private var dismiss
    @AppStorage("webapps.levels-seen") private var levelsSeen = false
    @State private var choice: WebBlockingLevel?
    @State private var softening = false
    let service: WebAppService

    private var site: String { service.id }
    private var enabled: Set<String> { WebBlockingLevel.enabledFlags(state.snapshot.toggles[site], site: site) }
    private var current: WebBlockingLevel.Match { WebBlockingLevel.match(enabled: enabled, site: site) }
    private var currentLevel: WebBlockingLevel? {
        if case .level(let level) = current { return level }
        return nil
    }
    private var strict: Bool { state.snapshot.isStrictModeActive }
    private var resting: Bool { state.groupSelectionRestSeconds > 0 }
    /// A different mode is picked but not applied yet.
    private var pendingChoice: WebBlockingLevel? { choice.flatMap { $0 == currentLevel ? nil : $0 } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(String(localized: "Blocking mode", table: "WebApps"))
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
                    .disabled(pendingChoice != nil)
                    .accessibilityIdentifier("webapps.level.custom")
                    Text(String(format: String(localized: "Switching to a weaker mode asks you to wait %lld s. While Strict mode is on, you can only switch to a stronger mode.", table: "WebApps"),
                                Int(SofteningWait.seconds)))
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
                .animation(.snappy(duration: 0.25), value: choice)
            }
            .background(SlowthAppearance.background)
            .onAppear {
                state.reload()
                if choice == nil { choice = currentLevel }
                levelsSeen = true
            }
            .onReceive(NotificationCenter.default.publisher(for: .slowthWebSettingsChanged)) { _ in
                // Custom changed the flags: show the mode they add up to now.
                state.reload()
                choice = currentLevel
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
                if pendingChoice != nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(String(localized: "Cancel")) { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Done")) { done() }
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("webapps.level.done")
                }
            }
            .alert(String(localized: "Heads up"), isPresented: Binding(
                get: { state.lastError != nil },
                set: { if !$0 { state.lastError = nil } }
            )) {
                Button(String(localized: "OK"), role: .cancel) { state.lastError = nil }
            } message: { Text(state.lastError ?? "") }
            .sheet(isPresented: $softening) {
                WebLevelSofteningSheet(service: service) {
                    softening = false
                    if let target = pendingChoice, apply(changes(to: target)) { dismiss() }
                }
                .tint(SlowthAppearance.sage)
            }
        }
        .tint(SlowthAppearance.sage)
        .presentationDetents([.large])
        .interactiveDismissDisabled(pendingChoice != nil)
    }

    // MARK: Rows

    private func levelRow(_ level: WebBlockingLevel) -> some View {
        let selected = choice == level
        let items = selected && level != .blackout ? level.items(for: site) : []
        return Button { choice = level } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 12) {
                    radio(selected)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(level.title).font(.body.weight(.semibold))
                            if level == currentLevel && pendingChoice != nil {
                                Text(String(localized: "Now", table: "WebApps"))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Text(level.detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    WebLevelBars(level: level).padding(.top, 5)
                }
                if !items.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(items, id: \.self) { item in
                            Label {
                                Text(item)
                            } icon: {
                                Image(systemName: "eye.slash")
                                    .foregroundStyle(.secondary)
                            }
                            .font(.subheadline)
                        }
                    }
                    .padding(.top, 10)
                    .padding(.leading, 34)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .top) { Divider().padding(.leading, 34) }
                    .padding(.top, 10)
                    .transition(.opacity)
                }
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

    /// Custom covers both hand-picked options and Off.
    private var customRow: some View {
        let selected = choice == nil
        return HStack(alignment: .top, spacing: 12) {
            radio(selected)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(String(localized: "Custom", table: "WebApps")).font(.body.weight(.semibold))
                    if current == .off {
                        Text(String(localized: "Off"))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                Text(String(localized: "Pick what to hide yourself, or turn it all off.", table: "WebApps"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Image(systemName: "slider.horizontal.3")
                .foregroundStyle(.secondary)
                .padding(.top, 2)
                .accessibilityHidden(true)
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
        .opacity(pendingChoice != nil ? 0.45 : 1)
    }

    private func radio(_ selected: Bool) -> some View {
        Circle()
            .strokeBorder(selected ? SlowthAppearance.sage : Color(uiColor: .systemGray3), lineWidth: 2)
            .background(Circle().inset(by: 5).fill(selected ? SlowthAppearance.sage : .clear))
            .frame(width: 22, height: 22)
            .padding(.top, 1)
            .accessibilityHidden(true)
    }

    // MARK: Changes

    private func changes(to target: WebBlockingLevel?) -> [WebBlockingLevel.Change] {
        WebBlockingLevel.changes(from: enabled, to: target, site: site,
                                 available: SiteFeature.available(for: site).map(\.rawValue))
    }

    /// Strict mode only moves up, and never to whole-site blocking (SharedStore refuses both).
    private func allowed(_ level: WebBlockingLevel) -> Bool {
        guard strict, level != currentLevel else { return true }
        let changes = changes(to: level)
        return !WebBlockingLevel.weakens(changes) && !changes.contains { $0.flag == "all" && $0.on }
    }

    private func done() {
        guard let target = pendingChoice else { return dismiss() }
        let changes = changes(to: target)
        if WebBlockingLevel.weakens(changes) {
            softening = true
        } else if apply(changes) {
            dismiss()
        }
    }

    @discardableResult
    private func apply(_ changes: [WebBlockingLevel.Change]) -> Bool {
        state.lastError = nil
        for change in changes {
            guard let feature = SiteFeature(rawValue: change.flag) else { continue }
            state.setSetting(feature, enabled: change.on, for: site)
            if state.lastError != nil { return false }
        }
        return true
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

/// Making a site less strict waits like removing a protected app (`SofteningWait`).
private struct WebLevelSofteningSheet: View {
    static var waitSeconds: TimeInterval { SofteningWait.seconds }

    let service: WebAppService
    let onConfirm: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var started = Date()
    @State private var waived = SofteningWait.isWaived()

    var body: some View {
        VStack(spacing: 22) {
            Image(service.icon)
                .resizable().renderingMode(.original).scaledToFit()
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(String(format: String(localized: "Make %@ less strict?", table: "WebApps"), service.title))
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                if !waived {
                    Text(String(format: String(localized: "Take a breath. The button unlocks in %d seconds.", table: "Interface"),
                                Int(Self.waitSeconds)))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)

            TimelineView(.periodic(from: started, by: 0.05)) { context in
                let left = SofteningWait.remaining(since: started, now: context.date, waived: waived)
                let elapsed = Self.waitSeconds - left
                let remaining = Int(ceil(left))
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

                    Button {
                        SofteningWait.didWait()
                        onConfirm()
                    } label: {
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
        for change in WebBlockingLevel.changes(from: enabled, to: .standard, site: site,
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
