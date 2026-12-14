#if os(iOS)
import SwiftUI
import Charts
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
    @Published private(set) var offerHandled = Insights.offerHandled
    @Published private(set) var summary = InsightsSummary()
    /// Shorts & Reels stopped per day over the last week, for the Settings chart.
    @Published private(set) var weekDays: [InsightsSummary.Day] = []
    /// The report extension reads the snapshot when it renders; show it only after it's written.
    @Published private(set) var snapshotReady = false
    /// Bumped only when the snapshot the report reads actually changes: the report is a
    /// remote view that only re-renders for a new identity or filter, and every new
    /// identity makes Screen Time load the data again.
    @Published private(set) var reportGeneration = 0
    /// Set by the delete row at the bottom of the Insights screen; it asks first.
    @Published var deleteRequested = false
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

    private func update<T: Equatable>(_ path: ReferenceWritableKeyPath<InsightsModel, T>, _ value: T) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    func reload() {
        update(\.enabled, Insights.isEnabled)
        update(\.startedAt, Insights.startedAt)
        update(\.offerHandled, Insights.offerHandled)
        guard enabled, let startedAt else {
            update(\.summary, InsightsSummary()); update(\.weekDays, []); return
        }
        let period = self.period
        let appTokens = Self.selectedAppTokens()
        Task.detached(priority: .userInitiated) {
            let ledger = Insights.ledger()
            let now = Date()
            let summary = InsightsSummary(ledger: ledger, startedAt: startedAt, now: now, period: period)
            let week = InsightsSummary.dailyStops(ledger: ledger, now: now)
            let webApps = InsightsSummary.dailyWebAppSeconds(ledger: ledger, now: now)
            let changed = InsightsModel.writeSnapshot(summary, period: period, appTokens: appTokens, webAppSecondsByDay: webApps)
            await MainActor.run {
                guard self.period == period else { return }
                if changed && self.snapshotReady { self.reportGeneration += 1 }
                self.update(\.summary, summary)
                self.update(\.weekDays, week)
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

    /// Returns whether the snapshot differs from the one already stored.
    @discardableResult
    nonisolated static func writeSnapshot(_ summary: InsightsSummary, period: InsightsPeriod, appTokens: Data?,
                                          webAppSecondsByDay: [String: Int]) -> Bool {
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
        // Whole minutes are enough for the chart, and a web app open for a few seconds
        // shouldn't make the report load again.
        snapshot.webAppSecondsByDay = webAppSecondsByDay.mapValues { $0 / 60 * 60 }.filter { $0.value > 0 }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(snapshot) else { return false }
        if AppGroup.defaults.data(forKey: InsightsKey.siteSnapshot) == data { return false }
        AppGroup.defaults.set(data, forKey: InsightsKey.siteSnapshot)
        return true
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
}

// MARK: - Entry points

/// Top of Settings: off by default. On, it shows this week's chart, which
/// opens the full Insights screen. Turning it on never asks for a system
/// permission (App Review 5.1.1(iv)): without Screen Time access Insights
/// shows Slowth's own counts.
struct InsightsSettingsCard: View {
    @ObservedObject var model: InsightsModel
    @State private var confirmDisable = false
    #if canImport(FamilyControls)
    @ObservedObject private var authorization = AuthorizationCenter.shared
    #endif

    var body: some View {
        Section {
            // The chart comes first; turned off, the section folds into the switch alone.
            if model.enabled {
                chart
            }
            Toggle(isOn: Binding(
                get: { model.enabled },
                set: { on in if on { model.enable() } else { confirmDisable = true } })) {
                Label(insightsText("Insights"), systemImage: "chart.bar.xaxis")
            }
            .accessibilityIdentifier("settings.insights.toggle")
        } footer: {
            if !model.enabled {
                Text(insightsText("Counts blocks, rests and pauses, and reads app time from Screen Time. Everything stays on this iPhone."))
            }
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

extension InsightsSettingsCard {
    /// With Screen Time: the same split screen-time chart as the Insights screen,
    /// drawn by the report extension. Taps don't reach the app through it, so a row
    /// under it opens Insights. Without Screen Time: Slowth's own daily counts.
    @ViewBuilder fileprivate var chart: some View {
        #if canImport(FamilyControls)
        if FamilyControlsAuth.isAuthorized(authorization.authorizationStatus),
           let filter = InsightsFilters.filter(for: model.period, startedAt: model.startedAt,
                                               screenTimeSince: Insights.screenTimeSince) {
            InsightsReportLoading {
                if model.snapshotReady {
                    DeviceActivityReport(DeviceActivityReport.Context(InsightsReportKind.contextName(.chart, model.period)), filter: filter)
                        .id(model.reportGeneration)
                }
            }
            .frame(height: 300)
            .listRowInsets(EdgeInsets())
            NavigationLink {
                InsightsView(model: model)
            } label: {
                Text(insightsText("Show details"))
            }
            .accessibilityIdentifier("settings.insights")
        } else {
            countersChart
        }
        #else
        countersChart
        #endif
    }

    private var countersChart: some View {
        NavigationLink {
            InsightsView(model: model)
        } label: {
            InsightsWeekChart(days: model.weekDays)
        }
        .accessibilityIdentifier("settings.insights")
    }
}

/// Seven bars, Shorts & Reels stopped per day. Counters only: a Screen Time
/// report here would start the report extension every time Settings renders.
struct InsightsWeekChart: View {
    let days: [InsightsSummary.Day]

    private var total: Int { days.reduce(0) { $0 + $1.stopped } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(insightsText("Shorts & Reels stopped this week: \(total)"))
                .font(.subheadline.weight(.semibold))
            Chart(days) { day in
                BarMark(
                    x: .value(insightsText("Week"), day.date, unit: .day),
                    y: .value(insightsText("Shorts & Reels stopped"), day.stopped)
                )
                .foregroundStyle(SlowthAppearance.sage)
                .cornerRadius(3)
                // Each bar says its count, so the chart reads without an axis.
                .annotation(position: .top, spacing: 3) {
                    if day.stopped > 0 {
                        Text(day.stopped.formatted(.number.locale(L10n.locale)))
                            .font(.caption2.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .chartYScale(domain: 0...max(1, Double(days.map(\.stopped).max() ?? 0) * 1.25))
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                }
            }
            .chartYAxis(.hidden)
            .environment(\.locale, L10n.locale)
            .frame(height: 110)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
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

/// Shown under a Screen Time report until the extension draws over it: the report
/// paints an opaque list, so this stays visible only while data is loading.
struct InsightsReportLoading<Report: View>: View {
    /// The report is asked for a moment after the screen opens: going back right away
    /// then starts no Screen Time load that the next visit would have to wait behind.
    /// A report already loaded (`InsightsReportCache`) needs no wait.
    var delay: Duration = .milliseconds(400)
    @ViewBuilder let report: () -> Report
    @State private var requested = false

    var body: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 10) {
                ProgressView()
                Text(insightsText("Loading Screen Time data…"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 48)
            if requested { report() }
        }
        .task {
            if delay > .zero { try? await Task.sleep(for: delay) }
            if !Task.isCancelled { requested = true }
        }
    }
}

/// Collected since and Delete, after the report, styled like the report's own list rows.
struct InsightsDataCard: View {
    @ObservedObject var model: InsightsModel

    private var radius: CGFloat {
        if #available(iOS 26, *) { return 26 }
        return 10
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                if let startedAt = model.startedAt {
                    LabeledContent(insightsText("Collected since"),
                                   value: startedAt.formatted(.dateTime.month(.abbreviated).day().locale(L10n.locale)))
                        .padding(.horizontal, 16)
                        .frame(minHeight: 48)
                    Divider().padding(.leading, 16)
                }
                Button(role: .destructive) { model.deleteRequested = true } label: {
                    Text(insightsText("Delete insights data"))
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .padding(.horizontal, 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.red)
                .accessibilityIdentifier("insights.delete")
                .disabled(model.startedAt == nil)
            }
            .background(SlowthAppearance.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            Text(insightsText("Sites count Safari and Slowth web apps. Stored on this iPhone only."))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
        }
        .padding(.horizontal, 16)
    }
}

extension InsightsModel {
    /// The report's height, from what it will show: the chart, Slowth's counters, a row
    /// per selected app and up to every tracked site. It can't measure itself for the
    /// app, so this errs long; a little space before the rows below beats clipping.
    var estimatedReportHeight: CGFloat {
        let scale = UIFontMetrics.default.scaledValue(for: 1)
        var height: CGFloat = 40 + 420           // header and the screen-time chart
        let counters = [summary.stopped, summary.rests, summary.feedsHidden, summary.pausesUsed].filter { $0 > 0 }.count
        if counters > 0 { height += 36 + CGFloat(counters) * 48 * scale }
        #if canImport(FamilyControls)
        let apps = GroupedApps.orderedTokens.count
        #else
        let apps = 0
        #endif
        if apps > 0 { height += 52 + CGFloat(apps) * 62 * scale }
        height += 52 + CGFloat(InsightsTracked.sites.count) * 62 * scale
        return height + 24
    }
}

#if canImport(FamilyControls)
/// Keeps the Insights screen's report alive between visits. Each new report view makes
/// iOS prepare Screen Time again, and after a few quick visits that queued for 10–20 s
/// or more (checked on device); the same view put back on screen shows at once.
@MainActor
final class InsightsReportCache {
    static let shared = InsightsReportCache()
    private var key: String?
    private var controller: UIViewController?

    /// Changes whenever the report must load again: new counters, or a new range.
    static func key(model: InsightsModel, filter: DeviceActivityFilter) -> String {
        "\(model.period.rawValue)|\(model.reportGeneration)|\(String(describing: filter.segmentInterval))"
    }

    func has(_ key: String) -> Bool { controller != nil && self.key == key }

    func controller<Content: View>(_ key: String, content: () -> Content) -> UIViewController {
        if let controller, self.key == key { return controller }
        let host = UIHostingController(rootView: content())
        host.view.backgroundColor = .clear
        self.key = key
        controller = host
        return host
    }
}

/// Puts the cached report into the screen, moving it from where it was shown before.
struct CachedInsightsReport<Content: View>: UIViewControllerRepresentable {
    let key: String
    @ViewBuilder let content: () -> Content

    func makeUIViewController(context: Context) -> UIViewController {
        let container = UIViewController()
        container.view.backgroundColor = .clear
        attach(to: container)
        return container
    }

    func updateUIViewController(_ container: UIViewController, context: Context) {
        if container.children.first !== InsightsReportCache.shared.controller(key, content: content) {
            attach(to: container)
        }
    }

    private func attach(to container: UIViewController) {
        let report = InsightsReportCache.shared.controller(key, content: content)
        container.children.forEach { old in
            old.willMove(toParent: nil); old.view.removeFromSuperview(); old.removeFromParent()
        }
        if report.parent != nil {
            report.willMove(toParent: nil); report.view.removeFromSuperview(); report.removeFromParent()
        }
        container.addChild(report)
        report.view.frame = container.view.bounds
        report.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.view.addSubview(report.view)
        report.didMove(toParent: container)
    }
}

enum InsightsFilters {
    /// Screen Time data is read only inside the report extension; the app only
    /// says which days to look at.
    static func filter(for period: InsightsPeriod, startedAt: Date?, screenTimeSince: Date?, now: Date = Date(),
                       calendar: Calendar = .current) -> DeviceActivityFilter? {
        let today = calendar.startOfDay(for: now)
        let start: Date?
        switch period {
        case .day: start = calendar.date(byAdding: .day, value: -6, to: today)
        case .sixtyDays: start = calendar.date(byAdding: .day, value: -59, to: today)
        case .week:
            // This week and the week before it, for the comparison. Screen Time
            // already has them when Insights is turned on, so they show right away;
            // after the data is deleted, nothing from before that.
            guard startedAt != nil, let twoWeeks = calendar.date(byAdding: .day, value: -13, to: today) else { return nil }
            start = max(screenTimeSince.map { calendar.startOfDay(for: $0) } ?? twoWeeks, twoWeeks)
        case .month:
            guard startedAt != nil else { return nil }
            // Bounded: the extension walks every app of every day in range.
            let earliest = calendar.date(byAdding: .day, value: -89, to: today) ?? today
            start = max(screenTimeSince.map { calendar.startOfDay(for: $0) } ?? earliest, earliest)
        }
        guard let start, let end = calendar.date(byAdding: .day, value: 1, to: today) else { return nil }
        // Only this kind of device: with Screen Time shared across devices, an iPad or a
        // Mac on the same Apple ID would otherwise add its time. iOS can't narrow it to
        // this one device, so a second iPhone on the same account still counts.
        let model: DeviceActivityData.Device.Model = UIDevice.current.userInterfaceIdiom == .pad ? .iPad : .iPhone
        return DeviceActivityFilter(segment: .daily(during: DateInterval(start: start, end: end)),
                                    users: .all, devices: .init([model]))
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
            .confirmationDialog(insightsText("Delete insights data?"), isPresented: $model.deleteRequested, titleVisibility: .visible) {
                Button(insightsText("Delete"), role: .destructive) { model.erase() }
                    .accessibilityIdentifier("insights.delete.confirm")
                Button(String(localized: "Cancel"), role: .cancel) {}
            } message: {
                Text(insightsText("All counts and history will be erased from this iPhone. This can't be undone."))
            }
            .onAppear { model.reload() }
            .accessibilityIdentifier("insights.view")
    }

    @ViewBuilder private var content: some View {
        #if canImport(FamilyControls)
        if screenTimeAuthorized, let filter = InsightsFilters.filter(for: model.period, startedAt: model.startedAt,
                                                                    screenTimeSince: Insights.screenTimeSince) {
            // The report can't reach the app (a link from it doesn't open Slowth), so it
            // gets a height estimated from what it will show, and the app's own rows
            // follow it on one scrolling page.
            ScrollView {
                VStack(spacing: 0) {
                    let key = InsightsReportCache.key(model: model, filter: filter)
                    InsightsReportLoading(delay: InsightsReportCache.shared.has(key) ? .zero : .milliseconds(400)) {
                        if model.snapshotReady {
                            CachedInsightsReport(key: key) {
                                DeviceActivityReport(DeviceActivityReport.Context(InsightsReportKind.contextName(.screen, model.period)), filter: filter)
                            }
                        }
                    }
                    .frame(height: model.estimatedReportHeight)
                    InsightsDataCard(model: model)
                        .padding(.bottom, 24)
                }
            }
            .background(Color(uiColor: .systemGroupedBackground))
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
            Section {
                if let startedAt = model.startedAt {
                    LabeledContent(insightsText("Collected since"),
                                   value: startedAt.formatted(.dateTime.month(.abbreviated).day().locale(L10n.locale)))
                }
                Button(insightsText("Delete insights data"), role: .destructive) { model.deleteRequested = true }
                    .accessibilityIdentifier("insights.delete")
                    .disabled(model.startedAt == nil)
            } footer: {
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

#endif
