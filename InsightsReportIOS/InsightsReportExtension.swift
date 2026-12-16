import DeviceActivity
import FamilyControls
import ManagedSettings
import Charts
import SwiftUI
import os

/// Timing of each report build, to find what makes loading slow (Console: subsystem
/// "Slowth.InsightsReport"). Durations and counts only, never app or site names.
private let reportLog = Logger(subsystem: "Slowth.InsightsReport", category: "load")

// Screen Time data never leaves this extension: the host app only chooses the
// days to show, and everything computed from Screen Time is drawn here.

@main
struct InsightsReportExtension: DeviceActivityReportExtension {
    var body: some DeviceActivityReportScene {
        // Week only for now (the app shows no period picker).
        InsightsScene(period: .week)
        InsightsChartScene(period: .week)
    }
}

struct InsightsScene: DeviceActivityReportScene {
    let context: DeviceActivityReport.Context
    let content: (InsightsReportData) -> InsightsReportView
    private let period: InsightsPeriod

    init(period: InsightsPeriod) {
        context = DeviceActivityReport.Context(InsightsReportKind.contextName(.screen, period))
        content = { InsightsReportView(data: $0) }
        self.period = period
    }

    func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> InsightsReportData {
        await InsightsReportData.make(from: data, period: period)
    }
}

/// The same screen-time chart alone, for the Insights section in Settings.
struct InsightsChartScene: DeviceActivityReportScene {
    let context: DeviceActivityReport.Context
    let content: (InsightsReportData) -> InsightsChartView
    private let period: InsightsPeriod

    init(period: InsightsPeriod) {
        context = DeviceActivityReport.Context(InsightsReportKind.contextName(.chart, period))
        content = { InsightsChartView(data: $0) }
        self.period = period
    }

    func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> InsightsReportData {
        await InsightsReportData.make(from: data, period: period)
    }
}

extension InsightsReportData {

    static func make(from data: DeviceActivityResults<DeviceActivityData>, period: InsightsPeriod) async -> InsightsReportData {
        let started = Date()
        var segments = 0, apps = 0, domains = 0
        defer {
            reportLog.notice("report built in \(Date().timeIntervalSince(started), format: .fixed(precision: 2)) s: \(segments) days, \(apps) apps, \(domains) sites")
        }
        let calendar = Calendar.current
        let snapshot = Self.snapshot(period)
        let selected = snapshot?.appTokens.flatMap { try? JSONDecoder().decode([ApplicationToken].self, from: $0) } ?? []
        let selectedSet = Set(selected)
        // Days before yesterday don't change any more: while this process lives, their
        // apps and sites are reused instead of walking every app of the day again.
        let settled = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: Date())) ?? Date()
        let cached = DayCache.shared.days(for: selectedSet)
        var days: [Date: InsightsReportData.Day] = [:]
        var intervalStart: Date?
        for await device in data {
            for await segment in device.activitySegments {
                // A report closed before it finished: stop, so the next one doesn't queue behind it.
                if Task.isCancelled { break }
                segments += 1
                let day = calendar.startOfDay(for: segment.dateInterval.start)
                intervalStart = min(intervalStart ?? day, day)
                if day < settled, var known = cached[day] {
                    known.total = (days[day]?.total ?? 0) + segment.totalActivityDuration
                    days[day] = known
                    continue
                }
                var value = days[day] ?? InsightsReportData.Day()
                value.total += segment.totalActivityDuration
                for await category in segment.categories {
                    if Task.isCancelled { break }
                    for await app in category.applications {
                        apps += 1
                        guard let token = app.application.token, selectedSet.contains(token) else { continue }
                        value.apps[token, default: 0] += app.totalActivityDuration
                    }
                    for await web in category.webDomains {
                        domains += 1
                        guard let domain = web.webDomain.domain,
                              let site = InsightsTracked.site(forDomain: domain) else { continue }
                        value.sites[site, default: 0] += web.totalActivityDuration
                    }
                }
                days[day] = value
                // Kept at once, so a report closed halfway still saves the next one this day.
                if day < settled, !Task.isCancelled { DayCache.shared.store([day: value], for: selectedSet) }
            }
        }
        return InsightsReportData(period: period, days: days, firstDay: intervalStart,
                                  today: calendar.startOfDay(for: Date()), snapshot: snapshot, selectedApps: selected)
    }

    /// One day of screen time in three parts: the apps chosen in Slowth, the sites
    /// Slowth tracks (Safari and its web apps), and everything else.
    struct Split: Identifiable {
        let date: Date
        let apps: TimeInterval
        let web: TimeInterval
        let other: TimeInterval
        var id: Date { date }
        var total: TimeInterval { apps + web + other }
    }

    func split(_ day: Date) -> Split {
        let value = days[day]
        let apps = value.map { $0.apps.values.reduce(0, +) } ?? 0
        let webApps = TimeInterval(snapshot?.webAppSecondsByDay?[InsightsSiteSnapshot.dayKey(day, calendar: calendar)] ?? 0)
        let web = (value.map { $0.sites.values.reduce(0, +) } ?? 0) + webApps
        // Web apps run inside Slowth, so Screen Time already counts them in the total.
        let total = max(value?.total ?? 0, apps + web)
        return Split(date: day, apps: apps, web: web, other: max(0, total - apps - web))
    }

    var lastSevenSplits: [Split] { (0..<7).map { split(calendar.date(byAdding: .day, value: $0 - 6, to: today) ?? today) } }

    /// Past days' apps and sites, kept for as long as the extension process lives.
    private final class DayCache: @unchecked Sendable {
        static let shared = DayCache()
        private let lock = NSLock()
        private var apps: Set<ApplicationToken> = []
        private var stored: [Date: InsightsReportData.Day] = [:]

        func days(for apps: Set<ApplicationToken>) -> [Date: InsightsReportData.Day] {
            lock.lock(); defer { lock.unlock() }
            return self.apps == apps ? stored : [:]
        }

        func store(_ days: [Date: InsightsReportData.Day], for apps: Set<ApplicationToken>) {
            lock.lock(); defer { lock.unlock() }
            if self.apps != apps { self.apps = apps; stored = [:] }
            stored.merge(days) { _, new in new }
        }
    }

    fileprivate static func snapshot(_ period: InsightsPeriod) -> InsightsSiteSnapshot? {
        guard let data = AppGroup.defaults.data(forKey: InsightsSiteSnapshot.defaultsKey),
              let snapshot = try? JSONDecoder().decode(InsightsSiteSnapshot.self, from: data),
              snapshot.period == period.rawValue else { return nil }
        return snapshot
    }
}

// MARK: - Data

struct InsightsReportData {
    struct Day {
        var total: TimeInterval = 0
        var apps: [ApplicationToken: TimeInterval] = [:]
        var sites: [String: TimeInterval] = [:]
    }

    /// One comparison: a per-day average now, against a per-day average then.
    struct Comparison {
        var current: TimeInterval
        var change: Double?
    }

    struct Bar: Identifiable {
        let id: Int
        let value: TimeInterval
        let label: String
    }

    let period: InsightsPeriod
    let days: [Date: Day]
    let firstDay: Date?
    let today: Date
    let snapshot: InsightsSiteSnapshot?
    let selectedApps: [ApplicationToken]
    var calendar: Calendar { .current }

    var hasScreenTime: Bool { days.values.contains { $0.total > 0 } }

    private func date(_ offset: Int, from day: Date) -> Date {
        calendar.date(byAdding: .day, value: offset, to: day) ?? day
    }

    private var start: Date { firstDay ?? today }
    private var dayCount: Int { (calendar.dateComponents([.day], from: start, to: today).day ?? 0) + 1 }

    /// Average per day over `count` days starting at `from`, clipped to today.
    private func average(_ value: (Day) -> TimeInterval, from: Date, count: Int) -> TimeInterval {
        // Only days since Insights started (or was erased): earlier days aren't zeros.
        let days = (0..<count).map { date($0, from: from) }.filter { $0 >= start && $0 <= today }
        guard !days.isEmpty else { return 0 }
        return days.reduce(0) { $0 + (self.days[$1].map(value) ?? 0) } / Double(days.count)
    }

    func comparison(_ value: (Day) -> TimeInterval) -> Comparison {
        func change(_ now: TimeInterval, _ then: TimeInterval) -> Double? {
            then > 60 ? (now - then) / then : nil
        }
        switch period {
        case .day:
            let now = days[today].map(value) ?? 0
            let yesterday = days[date(-1, from: today)].map(value) ?? 0
            return Comparison(current: now, change: change(now, yesterday))
        case .week:
            // This week against the week before; no percentage without last week's data.
            let now = average(value, from: date(-6, from: today), count: 7)
            let previous = average(value, from: date(-13, from: today), count: 7)
            return Comparison(current: now, change: change(now, previous))
        case .month:
            let months = monthStarts
            let now = average(value, from: months.last ?? today, count: 31)
            guard months.count >= 2, let first = months.first else { return Comparison(current: now, change: nil) }
            return Comparison(current: now, change: change(now, average(value, from: first, count: daysIn(first))))
        case .sixtyDays:
            let now = average(value, from: start, count: dayCount)
            guard dayCount >= 14 else { return Comparison(current: now, change: nil) }
            let first = average(value, from: start, count: 7)
            let last = average(value, from: date(-6, from: today), count: 7)
            return Comparison(current: now, change: change(last, first))
        }
    }

    private var monthStarts: [Date] {
        var result: [Date] = []
        var cursor = calendar.dateInterval(of: .month, for: start)?.start ?? start
        while cursor <= today {
            result.append(max(cursor, start))
            guard let next = calendar.date(byAdding: .month, value: 1, to: cursor) else { break }
            cursor = next
        }
        return result
    }

    private func daysIn(_ monthStart: Date) -> Int {
        let end = calendar.dateInterval(of: .month, for: monthStart)?.end ?? monthStart
        return max(1, calendar.dateComponents([.day], from: monthStart, to: end).day ?? 1)
    }

    struct DayValue: Identifiable {
        var id: Date { date }
        let date: Date
        let value: TimeInterval
    }

    /// The last seven days, oldest first, for the week chart.
    func lastSevenDays(_ value: (Day) -> TimeInterval) -> [DayValue] {
        (0..<7).map { index in
            let day = date(index - 6, from: today)
            return DayValue(date: day, value: days[day].map(value) ?? 0)
        }
    }

    func bars(_ value: (Day) -> TimeInterval) -> [Bar] {
        switch period {
        case .day:
            let symbols = calendar.veryShortWeekdaySymbols
            return (0..<7).map { index in
                let day = date(index - 6, from: today)
                return Bar(id: index, value: days[day].map(value) ?? 0,
                           label: symbols[calendar.component(.weekday, from: day) - 1])
            }
        case .week:
            let weeks = max(1, (dayCount + 6) / 7)
            return (0..<weeks).map { index in
                let label = index == 0 ? String(localized: "W1", table: "InsightsReport")
                    : index == weeks - 1 ? String(localized: "Now", table: "InsightsReport") : ""
                return Bar(id: index, value: average(value, from: date(index * 7, from: start), count: 7), label: label)
            }
        case .month:
            return monthStarts.enumerated().map { index, month in
                Bar(id: index, value: average(value, from: month, count: daysIn(month)),
                    label: month.formatted(.dateTime.month(.abbreviated)))
            }
        case .sixtyDays:
            let count = min(60, dayCount)
            let first = date(-(count - 1), from: today)
            return (0..<count).map { index in
                let day = date(index, from: first)
                let labelled = index == 0 || index == count - 1 || index == count / 2
                return Bar(id: index, value: days[day].map(value) ?? 0,
                           label: labelled ? day.formatted(.dateTime.month(.abbreviated).day()) : "")
            }
        }
    }

}

// MARK: - Views

private let sage = Color(uiColor: UIColor { traits in
    traits.userInterfaceStyle == .dark
        ? UIColor(red: 0.66, green: 0.81, blue: 0.62, alpha: 1)
        : UIColor(red: 0.27, green: 0.44, blue: 0.29, alpha: 1)
})

/// The report runs in its own process, which doesn't see the language chosen
/// for Slowth in Settings; the app mirrors it into the App Group.
private let reportBundle = ShieldLocalization.bundle(in: .main)
private let reportLocale: Locale = {
    let language = reportBundle.bundleURL.deletingPathExtension().lastPathComponent
    return reportBundle.bundleURL.pathExtension == "lproj" ? Locale(identifier: language) : .current
}()

/// The system lays this process out for the iPhone's language, not for Slowth's own.
private let reportDirection: LayoutDirection =
    reportLocale.language.characterDirection == .rightToLeft ? .rightToLeft : .leftToRight

private func text(_ key: String.LocalizationValue) -> String {
    String(localized: key, table: "InsightsReport", bundle: reportBundle, locale: reportLocale)
}

enum InsightsReportFormat {
    static func duration(_ seconds: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        var calendar = Calendar.current
        calendar.locale = reportLocale
        formatter.calendar = calendar
        formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : [.minute]
        formatter.zeroFormattingBehavior = .dropLeading
        return formatter.string(from: max(0, seconds.rounded())) ?? ""
    }

    static func change(_ value: Double) -> String {
        let percent = abs(value).formatted(.percent.precision(.fractionLength(0)).locale(reportLocale))
        return (value <= 0 ? "↓ " : "↑ ") + percent
    }

    /// Week only for now: every value is a per-day average over the week.
    static func perDay(_ seconds: TimeInterval, period: InsightsPeriod) -> String {
        let value = duration(seconds)
        return text("\(value) a day")
    }

    static func versus(_ change: Double, period: InsightsPeriod) -> String {
        let value = Self.change(change)
        return text("\(value) vs last week")
    }
}

/// The app's title bar can't tell that a report scrolls under it, so the report draws the
/// bar's background itself: clear at the top of the list, blurred once scrolled.
private struct ReportTopBar: ViewModifier {
    @State private var scrolled = false

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 1 } action: { scrolled = $1 }
                .overlay { if scrolled { bar } }
        } else {
            // No scroll position here: always blurred.
            content.overlay { bar }
        }
    }

    private var bar: some View {
        GeometryReader { geometry in
            // Zero where the report doesn't continue under a bar.
            let height = geometry.safeAreaInsets.top
            if height > 0 {
                Rectangle().fill(.bar)
                    .overlay(alignment: .bottom) { Divider() }
                    .frame(height: height)
                    .offset(y: -height)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct InsightsReportView: View {
    let data: InsightsReportData


    var body: some View {
        List {
            if isEmpty {
                Section {
                    Label(text("No data yet. Slowth is collecting your stats."), systemImage: "chart.bar")
                        .foregroundStyle(.secondary)
                } header: { daysHeader }
            } else {
                screenTimeSection
                countersSection
                byAppSection
                bySiteSection
            }
            Section {
                if let startedAt = data.snapshot?.startedAt {
                    LabeledContent(text("Collected since"),
                                   value: startedAt.formatted(.dateTime.month(.abbreviated).day().locale(reportLocale)))
                }
            } footer: {
                Text(text("Sites count Safari and Slowth web apps. Stored on this iPhone only."))
            }
        }
        .listStyle(.insetGrouped)
        .modifier(ReportTopBar())
        .tint(sage)
        .environment(\.locale, reportLocale)
        .environment(\.layoutDirection, reportDirection)
    }

    private var isEmpty: Bool { !data.hasScreenTime && data.snapshot?.hasCounts != true }

    @ViewBuilder private var daysHeader: some View {
        if let days = data.snapshot?.daysSinceStart {
            Text(text("Days since you started: \(days)"))
        }
    }

    // MARK: Screen time: this week's daily average and a split bar per day

    @ViewBuilder private var screenTimeSection: some View {
        if data.lastSevenSplits.contains(where: { $0.total >= 60 }) {
            Section {
                ScreenTimeChart(data: data)
                    .padding(.vertical, 8)
            } header: { daysHeader }
        }
    }

    // MARK: Slowth's own counts: rows with nothing to report are left out

    @ViewBuilder private var countersSection: some View {
        if let snapshot = data.snapshot, snapshot.hasCounts {
            Section {
                counterRow(snapshot.stopped, text("Shorts & Reels stopped"), "hand.raised.fill")
                counterRow(snapshot.rests, text("Rests taken"), "leaf.fill")
                counterRow(snapshot.feedsHidden, text("Feeds hidden in Safari"), "eye.slash.fill")
                if snapshot.pausesUsed > 0 {
                    valueRow(text("Pauses used"), "pause.circle.fill", "\(snapshot.pausesUsed) / \(snapshot.pausesOffered)")
                }
            } header: {
                if !data.lastSevenSplits.contains(where: { $0.total >= 60 }) { daysHeader }
            }
        }
    }

    @ViewBuilder private func counterRow(_ value: Int, _ title: String, _ symbol: String) -> some View {
        if value > 0 { valueRow(title, symbol, value.formatted(.number.locale(reportLocale))) }
    }

    private func valueRow(_ title: String, _ symbol: String, _ value: String) -> some View {
        LabeledContent {
            Text(verbatim: value).monospacedDigit()
        } label: {
            Label {
                Text(title)
            } icon: {
                Image(systemName: symbol).foregroundStyle(sage)
            }
        }
    }

    // MARK: By app: the apps selected in Slowth that were used

    @ViewBuilder private var byAppSection: some View {
        let used = data.selectedApps.compactMap { token -> (ApplicationToken, InsightsReportData.Comparison)? in
            let value = data.comparison { $0.apps[token] ?? 0 }
            return value.current >= 60 ? (token, value) : nil
        }
        if !used.isEmpty {
            Section(text("By app")) {
                ForEach(Array(used.enumerated()), id: \.offset) { _, item in
                    row(change: item.1.change) {
                        Label(item.0).labelStyle(.iconOnly).frame(width: 30, height: 30)
                    } title: {
                        Label(item.0).labelStyle(.titleOnly)
                    } detail: {
                        InsightsReportFormat.perDay(item.1.current, period: data.period)
                    }
                }
            }
        }
    }

    // MARK: By site: only sites with time or Slowth activity this week

    @ViewBuilder private var bySiteSection: some View {
        let used = InsightsTracked.sites.compactMap { site -> (String, String, InsightsReportData.Comparison)? in
            let value = data.comparison { $0.sites[site.id] ?? 0 }
            let counted = data.snapshot?.sites[site.id]?.isEmpty == false
            return value.current >= 60 || counted ? (site.id, site.domain, value) : nil
        }
        if !used.isEmpty {
            Section(text("By site")) {
                ForEach(used, id: \.0) { id, domain, value in
                    row(change: value.change) {
                        Image("Service-" + id).resizable().frame(width: 30, height: 30)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .accessibilityHidden(true)
                    } title: {
                        Text(verbatim: domain)
                    } detail: {
                        siteDetail(id, safari: value.current)
                    }
                }
            }
        }
    }

    private func siteDetail(_ site: String, safari: TimeInterval) -> String {
        var parts: [String] = []
        if safari >= 60 { parts.append(InsightsReportFormat.perDay(safari, period: data.period)) }
        if let counts = data.snapshot?.sites[site] {
            if counts.webAppSeconds >= 60 { parts.append(text("Web app: \(counts.webAppSeconds / 60) min")) }
            if counts.shortsHidden > 0 { parts.append(text("Shorts hidden: \(counts.shortsHidden)")) }
            if counts.feedHidden > 0 { parts.append(text("Feeds hidden: \(counts.feedHidden)")) }
            if counts.redirects > 0 { parts.append(text("Redirects: \(counts.redirects)")) }
            if counts.blockedAttempts > 0 { parts.append(text("Blocked attempts: \(counts.blockedAttempts)")) }
        }
        return parts.joined(separator: " · ")
    }

    /// A list row; the percentage appears only when last week has data to compare.
    private func row<Icon: View, Title: View>(change: Double?,
                                              @ViewBuilder icon: () -> Icon, @ViewBuilder title: () -> Title,
                                              detail: () -> String) -> some View {
        let detailText = detail()
        return HStack(spacing: 12) {
            icon()
            VStack(alignment: .leading, spacing: 2) {
                title()
                if !detailText.isEmpty {
                    Text(detailText).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            if let change {
                Text(InsightsReportFormat.change(change))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(change <= 0 ? sage : .secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Screen-time chart (Insights screen and Settings)

private enum ScreenTimePart: CaseIterable {
    case apps, web, other

    var title: String {
        switch self {
        case .apps: return text("Selected apps")
        case .web: return text("Tracked sites")
        case .other: return text("Other apps")
        }
    }

    var color: Color {
        switch self {
        case .apps: return sage
        case .web: return Color(uiColor: .systemOrange)
        case .other: return Color(uiColor: .systemGray3)
        }
    }

    func seconds(_ split: InsightsReportData.Split) -> TimeInterval {
        switch self {
        case .apps: return split.apps
        case .web: return split.web
        case .other: return split.other
        }
    }
}

/// Screen time per day, each bar split into the apps chosen in Slowth, the sites
/// it tracks and everything else, with the day's total on top.
struct ScreenTimeChart: View {
    let data: InsightsReportData

    var body: some View {
        let week = data.lastSevenSplits
        let total = data.comparison(\.total)
        let top = max(60, week.map(\.total).max() ?? 0) / 60
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(text("Total screen time"))
                    .font(.subheadline).foregroundStyle(.secondary)
                Text(InsightsReportFormat.perDay(total.current, period: data.period))
                    .font(.system(.title, design: .rounded).weight(.bold))
                if let change = total.change {
                    Text(InsightsReportFormat.versus(change, period: data.period))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(change <= 0 ? sage : .secondary)
                }
            }
            Chart(week) { day in
                ForEach(ScreenTimePart.allCases, id: \.self) { part in
                    BarMark(x: .value("Day", day.date, unit: .day),
                            y: .value("Minutes", part.seconds(day) / 60))
                        .foregroundStyle(by: .value("Part", part.title))
                        .annotation(position: .top, spacing: 3) {
                            if part == .other, day.total >= 60 {
                                Text(verbatim: Duration.seconds(day.total).formatted(
                                    .units(allowed: [.hours, .minutes], width: .narrow).locale(reportLocale)))
                                    .font(.caption2.weight(.medium))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                        }
                }
            }
            .chartForegroundStyleScale(domain: ScreenTimePart.allCases.map(\.title),
                                       range: ScreenTimePart.allCases.map(\.color))
            .chartYScale(domain: 0...(top * 1.25))
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { value in
                    AxisValueLabel(centered: true) {
                        if let date = value.as(Date.self) {
                            Text(verbatim: date.formatted(.dateTime.weekday(.narrow).locale(reportLocale)))
                        }
                    }
                }
            }
            .chartLegend(position: .bottom, alignment: .leading, spacing: 10)
            .frame(height: 170)
            // Seven labels side by side: larger ones overlap and squeeze the bars to nothing.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Settings: the chart alone, on the card colour of the row it sits in.
struct InsightsChartView: View {
    let data: InsightsReportData

    var body: some View {
        Group {
            if data.lastSevenSplits.contains(where: { $0.total >= 60 }) {
                ScreenTimeChart(data: data)
            } else {
                Label(text("No data yet. Slowth is collecting your stats."), systemImage: "chart.bar")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(white: 0.125, alpha: 1) : .secondarySystemGroupedBackground
        }))
        .tint(sage)
        .environment(\.locale, reportLocale)
        .environment(\.layoutDirection, reportDirection)
    }
}
