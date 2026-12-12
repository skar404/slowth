#if os(iOS)
import SwiftUI
#if canImport(FamilyControls)
import FamilyControls
import DeviceActivity
#endif

private func insightsText(_ key: String.LocalizationValue) -> String {
    String(localized: key, table: "Interface")
}

// MARK: - Model

@MainActor
final class InsightsModel: ObservableObject {
    @Published private(set) var enabled = Insights.isEnabled
    @Published private(set) var startedAt = Insights.startedAt
    @Published private(set) var showOnApps = Insights.showOnApps
    @Published private(set) var offerHandled = Insights.offerHandled
    @Published private(set) var summary = InsightsSummary()
    @Published private(set) var weekSummary = InsightsSummary()
    /// The report extension reads the snapshot when it renders; show it only after it's written.
    @Published private(set) var snapshotReady = false
    /// Bumped when the counters change: the report is a remote view that only
    /// re-renders for a new identity or filter, not when the App Group snapshot changes.
    @Published private(set) var reportGeneration = 0
    /// Week only for now; Day / Month / 60 days stay in the code for later.
    let period: InsightsPeriod = .week

    /// One instance for the whole app. Hold it as a plain `let` in large
    /// screens so Insights updates don't invalidate their whole body.
    static let shared = InsightsModel()

    private var observer: NSObjectProtocol?

    private init() {
        Insights.markFirstLaunchIfNeeded()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--seed-insights") { Insights.seedDemoData() }
        #endif
        observer = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.reload() } }
        reload()
    }

    deinit { observer.map(NotificationCenter.default.removeObserver) }

    /// Offer Insights after three days of use, and only once. Never offered
    /// before Screen Time access exists: turning it on must not lead to a
    /// system permission prompt (App Review 5.1.1(iv)).
    func shouldOffer(screenTimeAuthorized: Bool, now: Date = Date()) -> Bool {
        guard !enabled, !offerHandled, screenTimeAuthorized,
              let first = Insights.firstLaunchAt else { return false }
        return now.timeIntervalSince(first) >= 3 * 86_400
    }

    private func update<T: Equatable>(_ path: ReferenceWritableKeyPath<InsightsModel, T>, _ value: T) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    func reload() {
        update(\.enabled, Insights.isEnabled)
        update(\.startedAt, Insights.startedAt)
        update(\.showOnApps, Insights.showOnApps)
        update(\.offerHandled, Insights.offerHandled)
        guard enabled, let startedAt else {
            update(\.summary, InsightsSummary()); update(\.weekSummary, InsightsSummary()); return
        }
        let period = self.period
        let appTokens = Self.selectedAppTokens()
        Task.detached(priority: .userInitiated) {
            let ledger = Insights.ledger()
            let now = Date()
            let summary = InsightsSummary(ledger: ledger, startedAt: startedAt, now: now, period: period)
            let week = period == .week ? summary : InsightsSummary(ledger: ledger, startedAt: startedAt, now: now, period: .week)
            InsightsModel.writeSnapshot(summary, period: period, appTokens: appTokens)
            await MainActor.run {
                guard self.period == period else { return }
                if self.summary != summary { self.reportGeneration += 1 }
                self.update(\.summary, summary)
                self.update(\.weekSummary, week)
                self.update(\.snapshotReady, true)
            }
        }
    }

    /// The apps the user chose to protect, as opaque tokens for the report.
    private static func selectedAppTokens() -> Data? {
        #if canImport(FamilyControls)
        let tokens = GroupedApps.orderedTokens
        return tokens.isEmpty ? nil : try? JSONEncoder().encode(tokens)
        #else
        return nil
        #endif
    }

    nonisolated static func writeSnapshot(_ summary: InsightsSummary, period: InsightsPeriod, appTokens: Data?) {
        var snapshot = InsightsSiteSnapshot(period: period.rawValue, sites: summary.sites.mapValues {
            .init(shortsHidden: $0.shortsHidden, feedHidden: $0.feedHidden, redirects: $0.redirects,
                  blockedAttempts: $0.blockedAttempts, webAppSeconds: $0.webAppSeconds)
        })
        snapshot.daysSinceStart = summary.daysSinceStart
        snapshot.stopped = summary.stopped
        snapshot.rests = summary.rests
        snapshot.feedsHidden = summary.feedsHidden
        snapshot.pausesUsed = summary.pausesUsed
        snapshot.pausesOffered = summary.pausesOffered
        snapshot.appTokens = appTokens
        if let data = try? JSONEncoder().encode(snapshot) {
            AppGroup.defaults.set(data, forKey: InsightsKey.siteSnapshot)
        }
    }

    func enable() { Insights.enable(); reload() }
    func declineOffer() { Insights.setOfferHandled(); reload() }
    func disable(erasingData: Bool) {
        Insights.disable(erasingData: false)
        if erasingData { erase() } else { reload() }
    }
    /// SQLite work never runs on the main thread.
    func erase() {
        Task.detached(priority: .userInitiated) {
            Insights.erase()
            await MainActor.run { self.reload() }
        }
    }
    func setShowOnApps(_ value: Bool) { Insights.setShowOnApps(value); reload() }
}

// MARK: - Entry points

/// Settings row: the opt-in screen while Insights is off, else Insights.
struct InsightsSettingsRow: View {
    @ObservedObject var model: InsightsModel

    var body: some View {
        Section {
            NavigationLink {
                InsightsRootView(model: model)
            } label: {
                Label(insightsText("Insights"), systemImage: "chart.bar.xaxis")
            }
            .accessibilityIdentifier("settings.insights")
        }
    }
}

struct InsightsRootView: View {
    @ObservedObject var model: InsightsModel

    var body: some View {
        if model.enabled {
            InsightsView(model: model)
        } else {
            InsightsOptInView(model: model, onFinish: nil)
        }
    }
}

/// Compact card on the Apps tab: the offer, or this week's progress.
struct InsightsAppsCard: View {
    @ObservedObject var model: InsightsModel
    let screenTimeAuthorized: Bool
    @State private var showOptIn = false

    var body: some View {
        if model.enabled && model.showOnApps {
            Section {
                NavigationLink {
                    InsightsView(model: model)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "chart.bar.xaxis")
                            .foregroundStyle(SlowthAppearance.sage)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(insightsText("Insights")).font(.subheadline.weight(.semibold))
                            badge
                        }
                    }
                    .padding(.vertical, 4)
                }
                .accessibilityIdentifier("apps.insights.card")
            }
        } else if model.shouldOffer(screenTimeAuthorized: screenTimeAuthorized) {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(insightsText("See your progress")).font(.headline)
                    Text(insightsText("Slowth can count what it blocked and how your time in selected apps changes week to week. It stays on this iPhone."))
                        .font(.subheadline).foregroundStyle(.secondary)
                    HStack {
                        Button(insightsText("Turn on Insights")) { showOptIn = true }
                            .buttonStyle(.borderedProminent)
                        Button(insightsText("Not now")) { model.declineOffer() }
                            .buttonStyle(.borderless)
                    }
                }
                .padding(.vertical, 6)
            }
            .sheet(isPresented: $showOptIn) {
                InsightsOptInView(model: model) { showOptIn = false }
            }
        }
    }

    // Counters only: a Screen Time report here would start the report
    // extension and a remote view every time the Apps list renders.
    private var badge: some View { counterBadge }

    private var counterBadge: some View {
        Text(model.weekSummary.isCollectingFirstWeek
             ? insightsText("Collecting your first week")
             : insightsText("Shorts & Reels stopped this week: \(model.weekSummary.stopped)"))
            .font(.caption).foregroundStyle(.secondary)
    }
}

// MARK: - Opt-in

struct InsightsOptInView: View {
    @ObservedObject var model: InsightsModel
    /// Set when presented as a sheet; nil when pushed from Settings.
    let onFinish: (() -> Void)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: "chart.bar.xaxis")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 88, height: 88)
                    .background(SlowthAppearance.sage, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .accessibilityHidden(true)
                Text(insightsText("See your progress"))
                    .font(.largeTitle.bold())
                    .padding(.top, 20)
                Text(insightsText("Slowth can count what it blocked and how your time in selected apps changes week to week."))
                    .font(.body).foregroundStyle(.secondary)
                    .padding(.top, 10)
                VStack(alignment: .leading, spacing: 16) {
                    point(insightsText("Stays on this iPhone."), insightsText("Nothing is uploaded, not even anonymously."))
                    point(insightsText("Off by default."), insightsText("Turn it off anytime in Settings."))
                    point(insightsText("Delete in one tap."), insightsText("Turning it off can erase everything collected."))
                }
                .padding(.top, 26)
            }
            .frame(maxWidth: 520, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 32)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 6) {
                Button {
                    model.enable()
                    onFinish?()
                } label: {
                    Text(insightsText("Turn on Insights")).font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .accessibilityIdentifier("insights.enable")
                Button(insightsText("Not now")) {
                    model.declineOffer()
                    onFinish?()
                }
                .frame(minHeight: 44)
            }
            .frame(maxWidth: 520)
            .padding(.horizontal, 28)
            .padding(.bottom, 12)
            .background(SlowthAppearance.background)
        }
        .background(SlowthAppearance.background)
        .tint(SlowthAppearance.sage)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func point(_ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(SlowthAppearance.sage)
                .accessibilityHidden(true)
            (Text(title).bold() + Text(verbatim: " ") + Text(detail))
                .font(.subheadline)
        }
    }
}

// MARK: - Insights

#if canImport(FamilyControls)
enum InsightsFilters {
    /// Screen Time data is read only inside the report extension; the app only
    /// says which days to look at.
    static func filter(for period: InsightsPeriod, startedAt: Date?, now: Date = Date(),
                       calendar: Calendar = .current) -> DeviceActivityFilter? {
        let today = calendar.startOfDay(for: now)
        let start: Date?
        switch period {
        case .day: start = calendar.date(byAdding: .day, value: -6, to: today)
        case .sixtyDays: start = calendar.date(byAdding: .day, value: -59, to: today)
        case .week:
            // This week and the week before it, for the comparison, but never
            // before Insights was turned on or last erased.
            guard let startedAt, let twoWeeks = calendar.date(byAdding: .day, value: -13, to: today) else { return nil }
            start = max(calendar.startOfDay(for: startedAt), twoWeeks)
        case .month:
            guard let startedAt else { return nil }
            // Bounded: the extension walks every app of every day in range.
            let earliest = calendar.date(byAdding: .day, value: -89, to: today) ?? today
            start = max(calendar.startOfDay(for: startedAt), earliest)
        }
        guard let start, let end = calendar.date(byAdding: .day, value: 1, to: today) else { return nil }
        return DeviceActivityFilter(segment: .daily(during: DateInterval(start: start, end: end)))
    }
}
#endif

struct InsightsView: View {
    @ObservedObject var model: InsightsModel
    #if canImport(FamilyControls)
    @ObservedObject private var authorization = AuthorizationCenter.shared
    private var screenTimeAuthorized: Bool { FamilyControlsAuth.isAuthorized(authorization.authorizationStatus) }
    #else
    private var screenTimeAuthorized: Bool { false }
    #endif

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .tint(SlowthAppearance.sage)
            .navigationTitle(insightsText("Insights"))
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        InsightsSettingsView(model: model)
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel(insightsText("Manage Insights"))
                    .accessibilityIdentifier("insights.manage")
                }
            }
            .onAppear { model.reload() }
            .accessibilityIdentifier("insights.view")
    }

    @ViewBuilder private var content: some View {
        #if canImport(FamilyControls)
        if screenTimeAuthorized, let filter = InsightsFilters.filter(for: model.period, startedAt: model.startedAt) {
            // One report for the whole screen: it scrolls and sizes itself inside
            // the extension, so no fixed-height boxes with blank space or clipping.
            if model.snapshotReady {
                DeviceActivityReport(DeviceActivityReport.Context(InsightsReportKind.contextName(.screen, model.period)), filter: filter)
                    .id(model.reportGeneration)
            } else {
                ProgressView()
            }
        } else {
            countersOnly
        }
        #else
        countersOnly
        #endif
    }

    /// Without Screen Time access: Slowth's own counts, in the same native list.
    private var countersOnly: some View {
        let summary = model.summary
        return List {
            Section {
                Label(insightsText("Set up Apps to see your screen time here."), systemImage: "hourglass")
                    .foregroundStyle(.secondary)
            } header: {
                Text(insightsText("Days since you started: \(summary.daysSinceStart)"))
            }
            if summary.hasCounts {
                Section {
                    counterRow(summary.stopped, insightsText("Shorts & Reels stopped"), "hand.raised.fill")
                    counterRow(summary.rests, insightsText("Rests taken"), "leaf.fill")
                    counterRow(summary.feedsHidden, insightsText("Feeds hidden in Safari"), "eye.slash.fill")
                    if summary.pausesUsed > 0 {
                        valueRow(insightsText("Pauses used"), "pause.circle.fill", "\(summary.pausesUsed) / \(summary.pausesOffered)")
                    }
                }
                let sites = InsightsTracked.sites.filter { summary.sites[$0.id] != nil }
                if !sites.isEmpty {
                    Section(insightsText("By site")) {
                        ForEach(sites, id: \.id) { site in
                            HStack(spacing: 12) {
                                Image("Service-" + site.id).resizable().frame(width: 30, height: 30)
                                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: site.domain)
                                    Text(InsightsFormat.counts(summary.sites[site.id] ?? .init()))
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            } else {
                Section {
                    Label(insightsText("No data yet. Slowth is collecting your stats."), systemImage: "chart.bar")
                        .foregroundStyle(.secondary)
                }
            }
            Section {} footer: {
                Text(insightsText("Sites count Safari and Slowth web apps. Stored on this iPhone only."))
            }
        }
        .listStyle(.insetGrouped)
    }

    @ViewBuilder private func counterRow(_ value: Int, _ title: String, _ symbol: String) -> some View {
        if value > 0 { valueRow(title, symbol, value.formatted()) }
    }

    private func valueRow(_ title: String, _ symbol: String, _ value: String) -> some View {
        LabeledContent {
            Text(verbatim: value).monospacedDigit()
        } label: {
            Label {
                Text(title)
            } icon: {
                Image(systemName: symbol).foregroundStyle(SlowthAppearance.sage)
            }
        }
    }
}

enum InsightsFormat {
    static func counts(_ counts: InsightsSummary.Site) -> String {
        var parts: [String] = []
        if counts.webAppSeconds >= 60 { parts.append(String(localized: "Web app: \(counts.webAppSeconds / 60) min", table: "Interface")) }
        if counts.shortsHidden > 0 { parts.append(String(localized: "Shorts hidden: \(counts.shortsHidden)", table: "Interface")) }
        if counts.feedHidden > 0 { parts.append(String(localized: "Feeds hidden: \(counts.feedHidden)", table: "Interface")) }
        if counts.redirects > 0 { parts.append(String(localized: "Redirects: \(counts.redirects)", table: "Interface")) }
        if counts.blockedAttempts > 0 { parts.append(String(localized: "Blocked attempts: \(counts.blockedAttempts)", table: "Interface")) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Settings → Insights

struct InsightsSettingsView: View {
    @ObservedObject var model: InsightsModel
    @State private var confirmDisable = false
    @State private var confirmDelete = false

    var body: some View {
        Form {
            Section {
                Toggle(insightsText("Collect insights"), isOn: Binding(
                    get: { model.enabled },
                    set: { on in if on { model.enable() } else { confirmDisable = true } }))
                Toggle(insightsText("Show on Apps tab"), isOn: Binding(
                    get: { model.showOnApps }, set: { model.setShowOnApps($0) }))
                    .disabled(!model.enabled)
            } footer: {
                Text(insightsText("Counts blocks, rests and pauses, and reads app time from Screen Time. Everything stays on this iPhone."))
            }
            Section {
                if let startedAt = model.startedAt {
                    LabeledContent(insightsText("Collected since"),
                                   value: startedAt.formatted(.dateTime.month(.abbreviated).day().locale(L10n.locale)))
                }
                Button(insightsText("Delete insights data"), role: .destructive) { confirmDelete = true }
                    .accessibilityIdentifier("insights.delete")
                    .disabled(model.startedAt == nil)
            } header: {
                Text(insightsText("Data"))
            } footer: {
                Text(insightsText("Blocking keeps working. Leaves and app icons are not affected."))
            }
        }
        .scrollContentBackground(.hidden)
        .background(SlowthAppearance.background)
        .tint(SlowthAppearance.sage)
        .navigationTitle(insightsText("Insights"))
        .alert(insightsText("Delete insights data?"), isPresented: $confirmDelete) {
            Button(String(localized: "Cancel"), role: .cancel) {}
            Button(insightsText("Delete"), role: .destructive) { model.erase() }
                .accessibilityIdentifier("insights.delete.confirm")
        } message: {
            Text(insightsText("All counts and history will be erased from this iPhone. This can't be undone."))
        }
        .confirmationDialog(insightsText("Turn off Insights?"), isPresented: $confirmDisable, titleVisibility: .visible) {
            Button(insightsText("Keep data")) { model.disable(erasingData: false) }
            Button(insightsText("Delete data"), role: .destructive) { model.disable(erasingData: true) }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(insightsText("Slowth stops counting. You can keep what was collected or erase it."))
        }
    }
}
#endif
