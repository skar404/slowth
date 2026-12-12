import DeviceActivity
import FamilyControls
import ManagedSettings
import Charts
import SwiftUI

// Screen Time data never leaves this extension: the host app only chooses the
// days to show, and everything computed from Screen Time is drawn here.

@main
struct InsightsReportExtension: DeviceActivityReportExtension {
    var body: some DeviceActivityReportScene {
        // Week only for now (the app shows no period picker).
        InsightsScene(period: .week)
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
        let calendar = Calendar.current
        let snapshot = Self.snapshot(period)
        let selected = snapshot?.appTokens.flatMap { try? JSONDecoder().decode([ApplicationToken].self, from: $0) } ?? []
        let selectedSet = Set(selected)
        var days: [Date: InsightsReportData.Day] = [:]
        var intervalStart: Date?
        for await device in data {
            for await segment in device.activitySegments {
                let day = calendar.startOfDay(for: segment.dateInterval.start)
                intervalStart = min(intervalStart ?? day, day)
                var value = days[day] ?? InsightsReportData.Day()
                value.total += segment.totalActivityDuration
                for await category in segment.categories {
                    for await app in category.applications {
                        guard let token = app.application.token, selectedSet.contains(token) else { continue }
                        value.apps[token, default: 0] += app.totalActivityDuration
                    }
                    for await web in category.webDomains {
                        guard let domain = web.webDomain.domain,
                              let site = InsightsTracked.site(forDomain: domain) else { continue }
                        value.sites[site, default: 0] += web.totalActivityDuration
                    }
                }
                days[day] = value
            }
        }
        return InsightsReportData(period: period, days: days, firstDay: intervalStart,
                                  today: calendar.startOfDay(for: Date()), snapshot: snapshot, selectedApps: selected)
    }

    private static func snapshot(_ period: InsightsPeriod) -> InsightsSiteSnapshot? {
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

struct InsightsReportView: View {
    let data: InsightsReportData

    private var appsTime: (InsightsReportData.Day) -> TimeInterval { { $0.apps.values.reduce(0, +) } }

    var body: some View {
        List {
            if isEmpty {
                Section {
                    Label(text("No data yet. Slowth is collecting your stats."), systemImage: "chart.bar")
                        .foregroundStyle(.secondary)
                } header: { daysHeader }
            } else {
                selectedAppsSection
                countersSection
                byAppSection
                totalSection
                bySiteSection
            }
            Section {} footer: {
                Text(text("Sites count Safari and Slowth web apps. Stored on this iPhone only."))
            }
        }
        .listStyle(.insetGrouped)
        .tint(sage)
        .environment(\.locale, reportLocale)
    }

    private var isEmpty: Bool { !data.hasScreenTime && data.snapshot?.hasCounts != true }

    @ViewBuilder private var daysHeader: some View {
        if let days = data.snapshot?.daysSinceStart {
            Text(text("Days since you started: \(days)"))
        }
    }

    // MARK: Selected apps: this week's daily average and a bar per day

    @ViewBuilder private var selectedAppsSection: some View {
        let week = data.lastSevenDays(appsTime)
        if !data.selectedApps.isEmpty, week.contains(where: { $0.value > 0 }) {
            let apps = data.comparison(appsTime)
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(text("Selected apps, daily average this week"))
                            .font(.subheadline).foregroundStyle(.secondary)
                        Text(InsightsReportFormat.duration(apps.current))
                            .font(.system(.largeTitle, design: .rounded).weight(.bold))
                        if let change = apps.change {
                            Text(InsightsReportFormat.versus(change, period: data.period))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(change <= 0 ? sage : .secondary)
                        }
                    }
                    weekChart(week)
                }
                .padding(.vertical, 8)
            } header: { daysHeader }
        }
    }

    private func weekChart(_ week: [InsightsReportData.DayValue]) -> some View {
        Chart(week) { day in
            BarMark(x: .value("Day", day.date, unit: .day), y: .value("Minutes", day.value / 60))
                .foregroundStyle(day.id == week.last?.id ? sage : sage.opacity(0.4))
                .cornerRadius(5)
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { value in
                AxisValueLabel(centered: true) {
                    if let date = value.as(Date.self) {
                        Text(verbatim: date.formatted(.dateTime.weekday(.narrow).locale(reportLocale)))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3]))
            }
        }
        .frame(height: 140)
        .accessibilityLabel(text("Selected apps, daily average this week"))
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
                if data.selectedApps.isEmpty || !data.lastSevenDays(appsTime).contains(where: { $0.value > 0 }) { daysHeader }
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

    // MARK: Total screen time

    @ViewBuilder private var totalSection: some View {
        let total = data.comparison(\.total)
        if total.current >= 60 {
            Section {
                row(change: total.change) {
                    Image(systemName: "hourglass").font(.body.weight(.semibold)).foregroundStyle(sage)
                        .frame(width: 30, height: 30)
                        .accessibilityHidden(true)
                } title: {
                    Text(text("Total screen time"))
                } detail: {
                    InsightsReportFormat.perDay(total.current, period: data.period)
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
