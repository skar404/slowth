import DeviceActivity
import SwiftUI

// Screen Time data never leaves this extension: the host app only chooses the
// days to show, and everything computed from Screen Time is drawn here.

@main
struct InsightsReportExtension: DeviceActivityReportExtension {
    var body: some DeviceActivityReportScene {
        InsightsScene(kind: .top, period: .day)
        InsightsScene(kind: .top, period: .week)
        InsightsScene(kind: .top, period: .month)
        InsightsScene(kind: .top, period: .sixtyDays)
        InsightsScene(kind: .lists, period: .day)
        InsightsScene(kind: .lists, period: .week)
        InsightsScene(kind: .lists, period: .month)
        InsightsScene(kind: .lists, period: .sixtyDays)
        InsightsScene(kind: .badge, period: .week)
    }
}

struct InsightsScene: DeviceActivityReportScene {
    let context: DeviceActivityReport.Context
    let content: (InsightsReportData) -> InsightsReportView
    private let period: InsightsPeriod

    init(kind: InsightsReportKind, period: InsightsPeriod) {
        context = DeviceActivityReport.Context(InsightsReportKind.contextName(kind, period))
        content = { InsightsReportView(kind: kind, data: $0) }
        self.period = period
    }

    func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> InsightsReportData {
        let calendar = Calendar.current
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
                        guard let bundle = app.application.bundleIdentifier,
                              let tracked = InsightsTracked.apps.first(where: { $0.bundleIDs.contains(bundle) }) else { continue }
                        value.apps[tracked.id, default: 0] += app.totalActivityDuration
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
                                  today: calendar.startOfDay(for: Date()), snapshot: Self.snapshot(period))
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
        var apps: [String: TimeInterval] = [:]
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
    var calendar: Calendar { .current }

    private func date(_ offset: Int, from day: Date) -> Date {
        calendar.date(byAdding: .day, value: offset, to: day) ?? day
    }

    private var start: Date { firstDay ?? today }
    private var dayCount: Int { (calendar.dateComponents([.day], from: start, to: today).day ?? 0) + 1 }

    /// Average per day over `count` days starting at `from`, clipped to today.
    private func average(_ value: (Day) -> TimeInterval, from: Date, count: Int) -> TimeInterval {
        let days = (0..<count).map { date($0, from: from) }.filter { $0 <= today }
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
            let now = average(value, from: date(-6, from: today), count: 7)
            guard dayCount >= 14 else { return Comparison(current: now, change: nil) }
            return Comparison(current: now, change: change(now, average(value, from: start, count: 7)))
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

    var trackedApps: (Day) -> TimeInterval { { $0.apps.values.reduce(0, +) } }
}

// MARK: - Views

private let sage = Color(uiColor: UIColor { traits in
    traits.userInterfaceStyle == .dark
        ? UIColor(red: 0.66, green: 0.81, blue: 0.62, alpha: 1)
        : UIColor(red: 0.27, green: 0.44, blue: 0.29, alpha: 1)
})
private let card = Color(uiColor: UIColor { traits in
    traits.userInterfaceStyle == .dark ? UIColor(white: 0.125, alpha: 1) : .secondarySystemGroupedBackground
})

private func text(_ key: String.LocalizationValue) -> String { String(localized: key, table: "InsightsReport") }

enum InsightsReportFormat {
    static func duration(_ seconds: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : [.minute]
        formatter.zeroFormattingBehavior = .dropLeading
        return formatter.string(from: max(0, seconds.rounded())) ?? ""
    }

    static func change(_ value: Double) -> String {
        let percent = abs(value).formatted(.percent.precision(.fractionLength(0)))
        return (value <= 0 ? "↓ " : "↑ ") + percent
    }

    static func perDay(_ seconds: TimeInterval, period: InsightsPeriod) -> String {
        let value = duration(seconds)
        return period == .day ? text("\(value) today") : text("\(value) a day")
    }

    static func versus(_ change: Double, period: InsightsPeriod) -> String {
        let value = Self.change(change)
        switch period {
        case .day: return text("\(value) vs yesterday")
        case .week: return text("\(value) vs week 1")
        case .month: return text("\(value) vs first month")
        case .sixtyDays: return text("\(value) first → last week")
        }
    }
}

struct InsightsReportView: View {
    let kind: InsightsReportKind
    let data: InsightsReportData

    var body: some View {
        switch kind {
        case .top: top
        case .lists: lists
        case .badge: badge
        }
    }

    // MARK: Top: total screen time + selected apps chart

    private var top: some View {
        let total = data.comparison(\.total)
        let apps = data.comparison(data.trackedApps)
        return VStack(spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "clock").font(.title2).foregroundStyle(sage).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(text("Total screen time")).font(.caption.weight(.semibold)).textCase(.uppercase).foregroundStyle(.secondary)
                    Text(InsightsReportFormat.perDay(total.current, period: data.period))
                        .font(.system(.title3, design: .rounded).weight(.bold))
                }
                Spacer(minLength: 0)
                if let change = total.change {
                    Text(InsightsReportFormat.change(change)).font(.subheadline.weight(.semibold)).foregroundStyle(sage)
                }
            }
            .padding(14)
            .background(card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(chartTitle).font(.caption.weight(.semibold)).textCase(.uppercase).foregroundStyle(sage)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(InsightsReportFormat.duration(apps.current))
                        .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    if let change = apps.change {
                        Text(InsightsReportFormat.versus(change, period: data.period))
                            .font(.subheadline.weight(.semibold)).foregroundStyle(sage)
                    }
                }
                chart(data.bars(data.trackedApps))
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(sage.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .padding(.horizontal, 2)
    }

    private var chartTitle: String {
        switch data.period {
        case .day: return text("YouTube + Instagram, last 7 days")
        case .week: return text("YouTube + Instagram, daily average by week")
        case .month: return text("YouTube + Instagram, daily average by month")
        case .sixtyDays: return text("YouTube + Instagram, last 60 days")
        }
    }

    private func chart(_ bars: [InsightsReportData.Bar]) -> some View {
        let peak = max(bars.map(\.value).max() ?? 0, 1)
        let spacing: CGFloat = bars.count > 20 ? 1 : 6
        return VStack(spacing: 4) {
            HStack(alignment: .bottom, spacing: spacing) {
                ForEach(bars) { bar in
                    UnevenRoundedRectangleCompat()
                        .fill(bar.id == bars.count - 1 ? sage : sage.opacity(bar.id >= bars.count / 2 ? 0.55 : 0.3))
                        .frame(height: max(2, 84 * bar.value / peak))
                }
            }
            .frame(height: 84, alignment: .bottom)
            HStack(spacing: spacing) {
                ForEach(bars) { bar in
                    Text(verbatim: bar.label).font(.system(size: 11)).foregroundStyle(.secondary)
                        .lineLimit(1).fixedSize().frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(chartTitle)
    }

    // MARK: Lists: By app + By site

    private var lists: some View {
        VStack(alignment: .leading, spacing: 6) {
            header(text("By app"))
            VStack(spacing: 0) {
                ForEach(Array(InsightsTracked.apps.enumerated()), id: \.offset) { index, app in
                    let value = data.comparison { $0.apps[app.id] ?? 0 }
                    row(icon: app.id, title: appName(app.id),
                        detail: InsightsReportFormat.perDay(value.current, period: data.period),
                        change: value.change, divider: index > 0)
                }
            }
            .background(card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            header(text("By site")).padding(.top, 14)
            VStack(spacing: 0) {
                ForEach(Array(InsightsTracked.sites.enumerated()), id: \.offset) { index, site in
                    let value = data.comparison { $0.sites[site.id] ?? 0 }
                    row(icon: site.id, title: site.domain, detail: siteDetail(site.id, safari: value.current),
                        change: value.change, divider: index > 0)
                }
            }
            .background(card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .padding(.horizontal, 2)
    }

    private func appName(_ id: String) -> String {
        switch id {
        case "youtube": return "YouTube"
        case "instagram": return "Instagram"
        default: return id
        }
    }

    private func siteDetail(_ site: String, safari: TimeInterval) -> String {
        var parts = [InsightsReportFormat.perDay(safari, period: data.period)]
        if let counts = data.snapshot?.sites[site] {
            if counts.webAppSeconds >= 60 { parts.append(text("Web app: \(counts.webAppSeconds / 60) min")) }
            if counts.shortsHidden > 0 { parts.append(text("Shorts hidden: \(counts.shortsHidden)")) }
            if counts.feedHidden > 0 { parts.append(text("Feeds hidden: \(counts.feedHidden)")) }
            if counts.redirects > 0 { parts.append(text("Redirects: \(counts.redirects)")) }
            if counts.blockedAttempts > 0 { parts.append(text("Blocked attempts: \(counts.blockedAttempts)")) }
        }
        return parts.joined(separator: " · ")
    }

    private func header(_ title: String) -> some View {
        Text(title).font(.footnote).textCase(.uppercase).foregroundStyle(.secondary).padding(.horizontal, 16)
    }

    private func row(icon: String, title: String, detail: String, change: Double?, divider: Bool) -> some View {
        VStack(spacing: 0) {
            if divider { Divider().padding(.leading, 56) }
            HStack(spacing: 12) {
                Image("Service-" + icon).resizable().frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title)
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
                if let change {
                    Text(InsightsReportFormat.change(change)).font(.subheadline.weight(.semibold))
                        .foregroundStyle(change <= 0 ? sage : .secondary)
                } else {
                    Text(verbatim: "—").foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
        }
    }

    // MARK: Badge (Apps tab)

    private var badge: some View {
        let apps = data.comparison(data.trackedApps)
        return Group {
            if let change = apps.change {
                Text(text("This week \(InsightsReportFormat.change(change))"))
            } else {
                Text(text("Collecting your first week"))
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Top-rounded bar, available on iOS 16.
private struct UnevenRoundedRectangleCompat: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = min(4, rect.width / 2, rect.height)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addQuadCurve(to: CGPoint(x: rect.minX + radius, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + radius), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
