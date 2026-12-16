import SwiftUI

/// One blocking mode for every site, in Web apps and in Safari. Shown the first
/// time Web apps opens, and later from its Blocking level row. Sites set to Off,
/// Blackout or Custom keep their settings (`WebBlockingLevel.followsSharedLevel`).
struct WebLevelChoiceSheet: View {

    @StateObject private var state = AppState()
    @Environment(\.dismiss) private var dismiss
    @State private var choice: WebBlockingLevel
    @State private var waitLeft = 0
    @State private var confirming = false
    let onClose: () -> Void

    init(onClose: @escaping () -> Void = {}) {
        self.onClose = onClose
        let current = WebBlockingLevel.sharedLevel(Self.matches(SharedStore.snapshot().toggles))
        _choice = State(initialValue: current ?? .standard)
    }

    private static let sites = WebAppService.allCases.map(\.id)

    private static func enabled(_ toggles: [String: SiteBlockingSettings]) -> [String: Set<String>] {
        Dictionary(uniqueKeysWithValues: sites.map { ($0, WebBlockingLevel.enabledFlags(toggles[$0], site: $0)) })
    }

    static func matches(_ toggles: [String: SiteBlockingSettings]) -> [String: WebBlockingLevel.Match] {
        enabled(toggles).reduce(into: [:]) { $0[$1.key] = WebBlockingLevel.match(enabled: $1.value, site: $1.key) }
    }

    private func changes(to level: WebBlockingLevel) -> [String: [WebBlockingLevel.Change]] {
        let available = Dictionary(uniqueKeysWithValues: Self.sites.map { ($0, SiteFeature.available(for: $0).map(\.rawValue)) })
        return WebBlockingLevel.sharedChanges(to: level, enabled: Self.enabled(state.snapshot.toggles), available: available)
    }

    private func weakens(_ level: WebBlockingLevel) -> Bool {
        changes(to: level).values.contains { WebBlockingLevel.weakens($0) }
    }

    private var current: WebBlockingLevel? { WebBlockingLevel.sharedLevel(Self.matches(state.snapshot.toggles)) }
    private var strict: Bool { state.snapshot.isStrictModeActive }
    private var resting: Bool { state.groupSelectionRestSeconds > 0 }
    private var keepsSome: Bool { Self.matches(state.snapshot.toggles).values.contains { !WebBlockingLevel.followsSharedLevel($0) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(String(localized: "How strict should Slowth be?", table: "WebApps"))
                        .font(.title2.bold())
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(String(localized: "One level for every site, here and in Safari. You can change any site later.", table: "WebApps"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 8)
                    ForEach(WebBlockingLevel.sharedLevels) { level in
                        option(level)
                    }
                    if keepsSome {
                        Text(String(localized: "Sites you turned off, blocked or set up yourself keep their settings.", table: "WebApps"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
                .disabled(resting)
            }
            .safeAreaInset(edge: .bottom) { confirm }
            .background(SlowthAppearance.background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel")) { close() }
                }
            }
            .alert(String(localized: "Heads up"), isPresented: Binding(
                get: { state.lastError != nil },
                set: { if !$0 { state.lastError = nil } }
            )) {
                Button(String(localized: "OK"), role: .cancel) { state.lastError = nil }
            } message: { Text(state.lastError ?? "") }
        }
        .tint(SlowthAppearance.sage)
        .onAppear { state.reload() }
        .task(id: choice) {
            // Less strict waits a moment, like removing a protected app.
            waitLeft = weakens(choice) && !SofteningWait.isWaived() ? Int(SofteningWait.seconds) : 0
            while waitLeft > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                waitLeft -= 1
            }
        }
    }

    /// Strict mode only moves up.
    private func allowed(_ level: WebBlockingLevel) -> Bool { !strict || !weakens(level) }

    private func option(_ level: WebBlockingLevel) -> some View {
        let selected = choice == level
        return Button { choice = level } label: {
            HStack(alignment: .top, spacing: 12) {
                Circle()
                    .strokeBorder(selected ? SlowthAppearance.sage : Color(uiColor: .systemGray3), lineWidth: 2)
                    .background(Circle().inset(by: 5).fill(selected ? SlowthAppearance.sage : .clear))
                    .frame(width: 22, height: 22)
                    .padding(.top, 1)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(level.title).font(.body.weight(.semibold))
                        if level == .standard {
                            Text(String(localized: "Recommended", table: "WebApps"))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(SlowthAppearance.sage)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(SlowthAppearance.sage.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                        }
                        if level == current {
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
                WebLevelBars(level: level)
                    .padding(.top, 5)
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
        .opacity(allowed(level) ? 1 : 0.45)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("webapps.sharedLevel." + level.rawValue)
    }

    private var confirm: some View {
        VStack(spacing: 6) {
            Button { if changedSites > 0 { confirming = true } else { close() } } label: {
                Text(waitLeft > 0
                     ? String(format: String(localized: "Less strict in %lld s", table: "WebApps"), waitLeft)
                     : String(localized: "Continue", table: "Interface"))
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, minHeight: 42)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .disabled(waitLeft > 0 || resting || !allowed(choice))
            .accessibilityIdentifier("webapps.sharedLevel.continue")
            .confirmationDialog(String(format: String(localized: "Change all sites to %@?", table: "WebApps"), choice.title),
                                isPresented: $confirming, titleVisibility: .visible) {
                Button(String(localized: "Change all sites", table: "WebApps"), action: apply)
                    .accessibilityIdentifier("webapps.sharedLevel.confirm")
                Button(String(localized: "Cancel"), role: .cancel) {}
            } message: {
                Text(String(format: String(localized: "This replaces the blocking level on %lld sites, here and in Safari.", table: "WebApps"), changedSites))
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(SlowthAppearance.background)
    }

    /// Sites the current choice would change: the confirmation names how many.
    private var changedSites: Int { changes(to: choice).count }

    private func apply() {
        if weakens(choice) { SofteningWait.didWait() }
        state.lastError = nil
        let changes = changes(to: choice)
        outer: for site in Self.sites {
            for change in changes[site] ?? [] {
                guard let feature = SiteFeature(rawValue: change.flag) else { continue }
                state.setSetting(feature, enabled: change.on, for: site)
                if state.lastError != nil { break outer }
            }
        }
        if state.lastError == nil { close() }
    }

    private func close() {
        onClose()
        dismiss()
    }
}

/// Settings row for the one-level-for-every-site choice; Web apps asks it once on the first visit.
struct WebLevelSettingsSection: View {
    @State private var toggles = SharedStore.snapshot().toggles
    @State private var showChoice = false

    private var title: String {
        WebBlockingLevel.sharedLevel(WebLevelChoiceSheet.matches(toggles))?.title
            ?? String(localized: "Mixed", table: "WebApps")
    }

    var body: some View {
        Section {
            Button { showChoice = true } label: {
                HStack {
                    Text(String(localized: "Blocking level", table: "WebApps"))
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    Text(title)
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.webLevel")
            .accessibilityValue(title)
            .onReceive(NotificationCenter.default.publisher(for: .slowthWebSettingsChanged)) { _ in
                toggles = SharedStore.snapshot().toggles
            }
            .onAppear { toggles = SharedStore.snapshot().toggles }
            .sheet(isPresented: $showChoice, onDismiss: { toggles = SharedStore.snapshot().toggles }) {
                WebLevelChoiceSheet()
                    .presentationDetents([.large])
            }
        } header: {
            Text(String(localized: "Web apps", table: "WebApps"))
        } footer: {
            Text(String(localized: "One level for every site, here and in Safari. You can change any site later.", table: "WebApps"))
        }
    }
}

#if DEBUG
#Preview("Shared level") {
    WebLevelChoiceSheet()
}
#endif
