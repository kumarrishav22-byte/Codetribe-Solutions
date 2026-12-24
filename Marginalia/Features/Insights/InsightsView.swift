import Charts
import SwiftData
import SwiftUI

/// What the reading adds up to. One hue throughout: every chart shows a single quantity.
struct InsightsView: View {
    enum Span: String, CaseIterable, Identifiable {
        case week = "Week", month = "Month", year = "Year"
        var id: String { rawValue }
    }

    @Query private var books: [Book]
    @Query(sort: \ReadingSession.startedAt, order: .reverse) private var sessions: [ReadingSession]
    @Query private var marks: [Annotation]
    @Environment(Preferences.self) private var preferences
    @State private var span = Span.week
    @State private var unit = GoalUnit.minutes

    var body: some View {
        let stats = ReadingStats(sessions.map(\.sample))
        ScrollView {
            if stats.totalMinutes < 1, !books.contains(where: { $0.status == .finished }) {
                EmptyNote(title: "Your story starts with a page", message: "Read for a minute or two and this page will begin to fill in.", symbol: "chart.bar")
            } else {
                VStack(alignment: .leading, spacing: Space.xl) {
                    Text(remark(stats)).font(.literary(.title2)).lineSpacing(4).marginRule(width: 3)
                    totals(stats)
                    // Charts wait for reading time; a book marked as finished has none of its own.
                    if stats.totalMinutes >= 1 {
                        activity(stats)
                        consistency(stats)
                        subjects(stats)
                        NavigationLink(value: Route.history) {
                            HStack { Text("Reading history"); Spacer(); Image(systemName: "chevron.right").foregroundStyle(Palette.inkSoft) }.font(.body.weight(.medium)).foregroundStyle(Palette.ink).leaf()
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(Space.margin)
            }
        }
        .navigationTitle("Insights")
        .paper()
        .onAppear { unit = preferences.goalUnit }
    }

    private func remark(_ stats: ReadingStats) -> String {
        if stats.totalMinutes < 1 { return "Your finished books are counted here. Time and pages begin the next time you read." }
        let days = stats.daysRead(inLast: 30, endingOn: .now)
        if days == 0 { return "It has been a while. Your books have kept your place." }
        let base = "You’ve read on \(days) of the last 30 days."
        guard let hour = stats.favouriteHour else { return base }
        let part = switch hour { case 5 ..< 12: "mornings"; case 12 ..< 17: "afternoons"; case 17 ..< 22: "evenings"; default: "late nights" }
        return "\(base) Your best company is \(part)."
    }

    private func totals(_ stats: ReadingStats) -> some View {
        VStack(alignment: .leading, spacing: Space.l) {
            HStack(alignment: .top) {
                Figure(value: "\(books.filter { $0.status == .finished }.count)", label: "Books finished")
                Figure(value: "\(books.filter { $0.status == .reading }.count)", label: "In progress")
                Figure(value: stats.totalMinutes < 1 ? "0 min" : Pace.describe(minutes: stats.totalMinutes), label: "Time reading")
            }
            HStack(alignment: .top) {
                Figure(value: stats.totalPages.formatted(), label: "Pages read")
                Figure(value: "\(marks.filter { $0.kind != .bookmark }.count)", label: "Passages kept")
                Figure(value: stats.totalMinutes < 1 ? "–" : "\(Int((stats.pagesPerMinute * 60).rounded()))", label: "Pages an hour")
            }
        }
        .leaf(padding: Space.l)
    }

    private func activity(_ stats: ReadingStats) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Activity").font(.literary(.title2, .semibold)).accessibilityAddTraits(.isHeader)
            Picker("Period", selection: $span.animation(Motion.settle)) { ForEach(Span.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            Picker("Measure", selection: $unit.animation(Motion.settle)) { ForEach(GoalUnit.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
            ActivityChart(points: points(stats), unit: unit, byMonth: span == .year, goal: span != .year && unit == preferences.goalUnit ? Double(preferences.goalAmount) : nil)
        }
    }

    private func points(_ stats: ReadingStats) -> [DayTotal] {
        switch span {
        case .week: stats.days(7, endingOn: .now)
        case .month: stats.days(30, endingOn: .now)
        case .year: stats.months(12, endingOn: .now)
        }
    }

    /// Twelve weeks of days, darker for longer reading. Empty days are simply quiet.
    private func consistency(_ stats: ReadingStats) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Consistency").font(.literary(.title2, .semibold)).accessibilityAddTraits(.isHeader)
            ConsistencyGrid(days: stats.days(84, endingOn: .now), goal: preferences.goalUnit == .minutes ? Double(preferences.goalAmount) : 20)
            Text("The last twelve weeks. A missed day is only a missed day.").font(.footnote).foregroundStyle(Palette.inkSoft)
        }
    }

    private func subjects(_ stats: ReadingStats) -> some View {
        let top = Array(stats.subjects.prefix(6))
        return VStack(alignment: .leading, spacing: Space.m) {
            Text("Where your time goes").font(.literary(.title2, .semibold)).accessibilityAddTraits(.isHeader)
            Chart(top) { item in
                BarMark(x: .value("Minutes", item.minutes), y: .value("Subject", item.subject.title), height: .fixed(14))
                    .foregroundStyle(Palette.accent)
                    .clipShape(UnevenRoundedRectangle(bottomTrailingRadius: 4, topTrailingRadius: 4))
                    .annotation(position: .trailing, spacing: 6) { Text(Pace.describe(minutes: item.minutes)).font(.caption).monospacedDigit().foregroundStyle(Palette.inkSoft) }
                    .accessibilityLabel(item.subject.title)
                    .accessibilityValue(Pace.describe(minutes: item.minutes))
            }
            .chartXAxis(.hidden)
            .chartXScale(domain: 0 ... max((top.first?.minutes ?? 1) * 1.35, 1))
            .chartYAxis { AxisMarks(position: .leading) { _ in AxisValueLabel().font(.subheadline).foregroundStyle(Palette.ink) } }
            .chartYScale(domain: top.map(\.subject.title))
            .frame(height: CGFloat(top.count) * 38 + 8)
        }
    }
}

/// Bars that can be scrubbed. The reading replaces the average while a finger is down.
private struct ActivityChart: View {
    let points: [DayTotal]
    let unit: GoalUnit
    let byMonth: Bool
    let goal: Double?
    @State private var selection: Date?

    private var component: Calendar.Component { byMonth ? .month : .day }
    private var selected: DayTotal? {
        selection.flatMap { date in points.first { Calendar.current.isDate($0.day, equalTo: date, toGranularity: component) } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            caption
            Chart {
                ForEach(points) { point in
                    BarMark(x: .value("Date", point.day, unit: component), y: .value(unit.title, point.amount(unit)), width: .ratio(points.count > 20 ? 0.7 : 0.45))
                        .foregroundStyle(Palette.accent.opacity(selected == nil || selected?.day == point.day ? 1 : 0.35))
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
                        .accessibilityLabel(label(point.day))
                        .accessibilityValue(value(point.amount(unit)))
                }
                if let goal {
                    RuleMark(y: .value("Goal", goal))
                        .lineStyle(StrokeStyle(lineWidth: 1))
                        .foregroundStyle(Palette.inkSoft.opacity(0.6))
                        .annotation(position: .top, alignment: .trailing, spacing: 2) { Text("Goal").font(.caption2).foregroundStyle(Palette.inkSoft) }
                }
            }
            .chartXSelection(value: $selection)
            .chartYScale(domain: 0 ... max(points.map { $0.amount(unit) }.max() ?? 0, goal ?? 0, 5) * 1.1)
            .chartXAxis {
                AxisMarks(values: .stride(by: component, count: points.count > 20 ? 7 : byMonth ? 2 : 1)) { _ in
                    AxisValueLabel(format: byMonth ? .dateTime.month(.narrow) : points.count > 20 ? .dateTime.day().month(.abbreviated) : .dateTime.weekday(.abbreviated), centered: true).foregroundStyle(Palette.inkSoft)
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Palette.rule)
                    AxisValueLabel().foregroundStyle(Palette.inkSoft)
                }
            }
            .frame(height: 200)
            .sensoryFeedback(.selection, trigger: selected?.day)
        }
        .leaf(padding: Space.m + 2)
    }

    private var caption: some View {
        let average = points.reduce(0) { $0 + $1.amount(unit) } / Double(max(points.count, 1))
        return VStack(alignment: .leading, spacing: 0) {
            Text(value(selected?.amount(unit) ?? average)).font(.literary(.title, .semibold)).monospacedDigit().contentTransition(.numericText())
            Text(selected.map { label($0.day) } ?? (byMonth ? "Monthly average" : "Daily average")).font(.subheadline).foregroundStyle(Palette.inkSoft)
        }
        .accessibilityElement(children: .combine)
    }

    private func label(_ day: Date) -> String {
        byMonth ? day.formatted(.dateTime.month(.wide).year()) : day.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    private func value(_ amount: Double) -> String {
        if unit == .minutes { return Pace.describe(minutes: amount) }
        let n = Int(amount.rounded())
        return "\(n) \(n == 1 ? "page" : "pages")"
    }
}

private struct ConsistencyGrid: View {
    let days: [DayTotal]
    let goal: Double

    private var weeks: [[DayTotal]] { stride(from: 0, to: days.count, by: 7).map { Array(days[$0 ..< min($0 + 7, days.count)]) } }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(weeks, id: \.first?.day) { week in
                VStack(spacing: 4) {
                    ForEach(week) { day in
                        RoundedRectangle(cornerRadius: 3).fill(fill(day.minutes)).aspectRatio(1, contentMode: .fit)
                    }
                }
            }
        }
        .frame(maxWidth: 420)
        .accessibilityElement()
        .accessibilityLabel("Read on \(days.filter { $0.minutes >= 1 }.count) of the last \(days.count) days")
    }

    private func fill(_ minutes: Double) -> Color {
        guard minutes >= 1 else { return Palette.rule.opacity(0.55) }
        let share = minutes / max(goal, 1)
        return Palette.accent.opacity(share >= 1 ? 1 : share >= 0.5 ? 0.7 : 0.42)
    }
}

/// Every sitting, newest first. The charts in plain figures.
struct HistoryView: View {
    @Query(sort: \ReadingSession.startedAt, order: .reverse) private var sessions: [ReadingSession]
    @Environment(LibraryService.self) private var library

    private var days: [(day: Date, sessions: [ReadingSession])] {
        let groups = Dictionary(grouping: sessions) { Calendar.current.startOfDay(for: $0.startedAt) }
        return groups.keys.sorted(by: >).map { ($0, groups[$0] ?? []) }
    }

    var body: some View {
        List {
            ForEach(days, id: \.day) { day in
                Section {
                    ForEach(day.sessions) { session in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(session.bookTitle).font(.literary(.body, .semibold))
                                Text(session.startedAt, style: .time).font(.caption).foregroundStyle(Palette.inkSoft)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(Pace.describe(minutes: session.seconds / 60))
                                if session.pages >= 1 { Text("\(Int(session.pages.rounded())) pages").font(.caption).foregroundStyle(Palette.inkSoft) }
                            }
                            .monospacedDigit()
                        }
                        .listRowBackground(Palette.raised)
                    }
                    .onDelete { offsets in
                        let doomed = offsets.map { day.sessions[$0] }
                        for session in doomed { library.delete(session) }
                    }
                } header: { Text(day.day, format: .dateTime.weekday(.wide).day().month(.wide)) }
            }
        }
        .scrollContentBackground(.hidden)
        .overlay { if sessions.isEmpty { EmptyNote(title: "No sittings yet", message: "Each time you read, it is recorded here, on this device.", symbol: "clock") } }
        .navigationTitle("Reading history")
        .paper()
    }
}
