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
    @Published var period: InsightsPeriod = .week { didSet { reload() } }

    private var observer: NSObjectProtocol?

    init() {
        Insights.markFirstLaunchIfNeeded()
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

    func reload() {
        enabled = Insights.isEnabled
        startedAt = Insights.startedAt
        showOnApps = Insights.showOnApps
        offerHandled = Insights.offerHandled
        guard enabled, let startedAt else {
            summary = InsightsSummary(); weekSummary = InsightsSummary(); return
        }
        let period = self.period
        Task.detached(priority: .userInitiated) {
            let ledger = Insights.ledger()
            let now = Date()
            let summary = InsightsSummary(ledger: ledger, startedAt: startedAt, now: now, period: period)
            let week = InsightsSummary(ledger: ledger, startedAt: startedAt, now: now, period: .week)
            InsightsModel.writeSiteSnapshot(summary, period: period)
            await MainActor.run {
                guard self.period == period else { return }
                self.summary = summary
                self.weekSummary = week
            }
        }
    }

    nonisolated static func writeSiteSnapshot(_ summary: InsightsSummary, period: InsightsPeriod) {
        let snapshot = InsightsSiteSnapshot(period: period.rawValue, sites: summary.sites.mapValues {
            .init(shortsHidden: $0.shortsHidden, feedHidden: $0.feedHidden, redirects: $0.redirects,
                  blockedAttempts: $0.blockedAttempts, webAppSeconds: $0.webAppSeconds)
        })
        if let data = try? JSONEncoder().encode(snapshot) {
            AppGroup.defaults.set(data, forKey: InsightsKey.siteSnapshot)
        }
    }

    func enable() { Insights.enable(); reload() }
    func declineOffer() { Insights.setOfferHandled(); reload() }
    func disable(erasingData: Bool) { Insights.disable(erasingData: erasingData); reload() }
    func erase() { Insights.erase(); reload() }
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

    @ViewBuilder private var badge: some View {
        #if canImport(FamilyControls)
        if screenTimeAuthorized && !model.weekSummary.isCollectingFirstWeek, let filter = InsightsFilters.filter(for: .week, startedAt: model.startedAt) {
            DeviceActivityReport(DeviceActivityReport.Context(InsightsReportKind.contextName(.badge, .week)), filter: filter)
                .frame(height: 20)
                .allowsHitTesting(false)
        } else {
            counterBadge
        }
        #else
        counterBadge
        #endif
    }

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
        case .week, .month:
            // Week and month compare against the first week after turning Insights on.
            guard let startedAt else { return nil }
            let earliest = calendar.date(byAdding: .day, value: -179, to: today) ?? today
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
        Form {
            Section {
                Picker(insightsText("Period"), selection: $model.period) {
                    Text(insightsText("Day")).tag(InsightsPeriod.day)
                    Text(insightsText("Week")).tag(InsightsPeriod.week)
                    Text(insightsText("Month")).tag(InsightsPeriod.month)
                    Text(insightsText("60 days")).tag(InsightsPeriod.sixtyDays)
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } header: {
                Text(sinceText).textCase(nil)
            }

            if model.summary.isCollectingFirstWeek {
                Section {
                    Label(insightsText("Collecting your first week. Comparisons start after 7 days."), systemImage: "hourglass")
                        .font(.subheadline)
                }
            }

            screenTimeTop

            Section {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    stat("\(model.summary.stopped)", insightsText("Shorts & Reels stopped"))
                    stat("\(model.summary.rests)", insightsText("Rests taken"))
                    stat("\(model.summary.feedsHidden)", insightsText("Feeds hidden in Safari"))
                    stat("\(model.summary.pausesUsed) / \(model.summary.pausesOffered)", insightsText("Pauses used"))
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            screenTimeLists

            Section {
                NavigationLink {
                    InsightsSettingsView(model: model)
                } label: {
                    Label(insightsText("Manage Insights"), systemImage: "gearshape")
                }
            } footer: {
                Text(insightsText("Sites count Safari and Slowth web apps. Stored on this iPhone only."))
            }
        }
        .scrollContentBackground(.hidden)
        .background(SlowthAppearance.background)
        .tint(SlowthAppearance.sage)
        .navigationTitle(insightsText("Insights"))
        .onAppear { model.reload() }
        .accessibilityIdentifier("insights.view")
    }

    private var sinceText: String {
        let days = model.summary.daysSinceStart
        return insightsText("Days since you started: \(days)")
    }

    @ViewBuilder private var screenTimeTop: some View {
        #if canImport(FamilyControls)
        if screenTimeAuthorized, let filter = InsightsFilters.filter(for: model.period, startedAt: model.startedAt) {
            Section {
                DeviceActivityReport(DeviceActivityReport.Context(InsightsReportKind.contextName(.top, model.period)), filter: filter)
                    .frame(height: 300)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
        } else {
            Section {
                Label(insightsText("Set up Apps to see your screen time here."), systemImage: "hourglass")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        #endif
    }

    @ViewBuilder private var screenTimeLists: some View {
        #if canImport(FamilyControls)
        if screenTimeAuthorized, let filter = InsightsFilters.filter(for: model.period, startedAt: model.startedAt) {
            Section {
                DeviceActivityReport(DeviceActivityReport.Context(InsightsReportKind.contextName(.lists, model.period)), filter: filter)
                    .frame(height: 470)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    // The extension reads the counters snapshot on render.
                    .id(model.summary)
            }
        } else {
            countersOnlySites
        }
        #else
        countersOnlySites
        #endif
    }

    /// Without Screen Time access: Slowth's own per-site counts.
    @ViewBuilder private var countersOnlySites: some View {
        let sites = InsightsTracked.sites.filter { model.summary.sites[$0.id] != nil }
        if !sites.isEmpty {
            Section(insightsText("By site")) {
                ForEach(sites, id: \.id) { site in
                    let counts = model.summary.sites[site.id] ?? .init()
                    HStack(spacing: 12) {
                        Image("Service-" + site.id).resizable().frame(width: 28, height: 28)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: site.domain)
                            Text(InsightsFormat.counts(counts)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value).font(.system(.title2, design: .rounded).weight(.bold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(SlowthAppearance.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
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
