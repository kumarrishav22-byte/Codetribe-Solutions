import SwiftData
import SwiftUI

/// Home answers one question first: what was I reading? Everything else is further down,
/// and sections with nothing to say are left out.
struct HomeView: View {
    @Query(sort: \Book.addedAt, order: .reverse) private var books: [Book]
    @Query(sort: \ReadingSession.startedAt, order: .reverse) private var sessions: [ReadingSession]
    @Query private var marks: [Annotation]
    @Environment(CatalogService.self) private var catalog
    @Environment(Preferences.self) private var preferences
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var phase
    @State private var today = Date.now

    private var current: [Book] {
        books.filter { $0.status == .reading }.sorted { ($0.lastOpenedAt ?? $0.addedAt) > ($1.lastOpenedAt ?? $1.addedAt) }
    }

    var body: some View {
        let stats = ReadingStats(sessions.map(\.sample))
        let owned = Set(books.compactMap(\.catalogID))
        let recommended = catalog.index.recommendations(interests: preferences.interests, readingHistory: books.filter { $0.status != .none }.map(\.subject), excluding: owned)
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                header
                if let book = current.first { ContinueCard(book: book, pace: stats.pagesPerMinute) } else { StartCard(handbook: books.first { $0.catalogID == Handbook.id }) }
                if current.count > 1 { Block("Also open") { LibraryShelf(books: Array(current.dropFirst()), width: 88) } }
                GoalCard(stats: stats, today: today)
                InsightCard(today: today)
                if let pick = catalog.index.bookOfTheDay(on: today, interests: preferences.interests) { BookOfTheDay(item: pick) }
                if !recommended.isEmpty {
                    Block("Recommended for you", detail: preferences.interests.isEmpty ? "A varied place to begin" : "From the subjects you chose") { CatalogShelf(items: recommended) }
                }
                journey(stats)
                recent
                Block("Reading paths", detail: "Books in an order that builds") { paths }
                Block("Explore by subject") { subjects }
            }
            .padding(.vertical, Space.m)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: Route.settings) { Image(systemName: "gearshape") }.accessibilityLabel("Settings").accessibilityIdentifier("settings")
            }
        }
        .paper()
        .onChange(of: phase) { _, now in if now == .active { today = .now } }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(today, format: .dateTime.weekday(.wide).day().month(.wide)).font(.subheadline).foregroundStyle(Palette.inkSoft)
            Text(greeting).font(.literary(.largeTitle, .semibold)).accessibilityAddTraits(.isHeader)
        }
        .padding(.horizontal, Space.margin)
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: today)
        let words = switch hour { case 5 ..< 12: "Good morning"; case 12 ..< 17: "Good afternoon"; case 17 ..< 22: "Good evening"; default: "Reading late" }
        return preferences.name.isEmpty ? words : "\(words), \(preferences.name)"
    }

    @ViewBuilder private func journey(_ stats: ReadingStats) -> some View {
        let finished = books.filter { $0.status == .finished }.count
        if stats.totalMinutes >= 1 || finished > 0 {
            Block("Your reading journey") {
                NavigationLink(value: Route.insights) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.l) {
                        Figure(value: "\(finished)", label: finished == 1 ? "book finished" : "books finished")
                        Figure(value: stats.totalMinutes < 1 ? "0 min" : Pace.describe(minutes: stats.totalMinutes), label: "spent reading")
                        Figure(value: "\(marks.filter { $0.kind != .bookmark }.count)", label: "passages kept")
                    }
                    .leaf(padding: Space.m + 2)
                }
                .buttonStyle(PressableStyle()).accessibilityIdentifier("insights")
                .accessibilityHint("Opens reading insights")
                .padding(.horizontal, Space.margin)
            }
        }
    }

    @ViewBuilder private var recent: some View {
        let added = Array(books.filter { $0.status != .reading && $0.catalogID != Handbook.id }.prefix(10))
        if !added.isEmpty { Block("Recently added", action: ("Library", { router.tab = .library })) { LibraryShelf(books: added, width: 96) } }
    }

    private var paths: some View {
        let finished = books.finishedIDs
        return ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: Space.m) {
                ForEach(catalog.index.paths) { path in
                    PathCard(path: path, finished: finished).frame(width: 260).frame(maxHeight: .infinity)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .scrollTargetLayout()
            .padding(.horizontal, Space.margin)
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
    }

    private var subjects: some View {
        FlowLayout {
            ForEach(Subject.allCases) { subject in
                NavigationLink(value: Route.subject(subject)) {
                    Label(subject.title, systemImage: subject.symbol)
                        .font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink)
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .background(Palette.raised, in: .capsule)
                        .overlay { Capsule().strokeBorder(subject.tint.opacity(0.45)) }
                }
                .buttonStyle(PressableStyle())
            }
        }
        .padding(.horizontal, Space.margin)
    }
}

struct Figure: View {
    let value: String, label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.literary(.title2, .semibold)).monospacedDigit().foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
            Text(label).font(.caption).foregroundStyle(Palette.inkSoft).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The open book. Tapping goes straight back to the page.
private struct ContinueCard: View {
    let book: Book
    let pace: Double
    @Environment(Router.self) private var router
    @State private var origin: CGRect?

    var body: some View {
        HStack(alignment: .center, spacing: Space.l) {
            Button { router.read(book, from: origin) } label: {
                CoverView(info: book.cover, width: 128).onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { origin = $0 }
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Continue \(book.title)")
            VStack(alignment: .leading, spacing: Space.s) {
                NavigationLink(value: Route.book(book.id)) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(book.title).font(.literary(.title2, .semibold)).foregroundStyle(Palette.ink).lineLimit(3)
                        Text(place).font(.subheadline).foregroundStyle(Palette.inkSoft).lineLimit(2)
                    }
                    .multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
                ProgressLine(fraction: book.progress).padding(.vertical, 2)
                Text(remaining).font(.caption).monospacedDigit().foregroundStyle(Palette.inkSoft)
                Button("Continue") { router.read(book, from: origin) }.buttonStyle(FilledButtonStyle()).accessibilityIdentifier("continue")
            }
        }
        .padding(.horizontal, Space.margin)
    }

    private var place: String { [book.chapter, book.author].compactMap { $0 }.first { !$0.isEmpty } ?? "" }

    private var remaining: String {
        let percent = book.progress.formatted(.percent.precision(.fractionLength(0)))
        guard let left = book.minutesLeft(pagesPerMinute: pace) else { return percent }
        return "\(percent) · \(Pace.describe(minutes: left)) left"
    }
}

/// Shown until a first book is under way.
private struct StartCard: View {
    let handbook: Book?
    @Environment(Router.self) private var router
    @State private var origin: CGRect?

    var body: some View {
        HStack(spacing: Space.l) {
            if let handbook {
                CoverView(info: handbook.cover, width: 104).onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { origin = $0 }
            }
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Open your first book").font(.literary(.title2, .semibold))
                Text(handbook == nil ? "Choose something from Discover and it will wait for you here." : "The Reader’s Handbook is already on your shelf: a short guide to reading well.").font(.subheadline).foregroundStyle(Palette.inkSoft)
                if let handbook {
                    Button("Start reading") { router.read(handbook, from: origin) }.buttonStyle(FilledButtonStyle()).padding(.top, Space.xs).accessibilityIdentifier("start-handbook")
                } else {
                    Button("Find a book") { router.tab = .discover }.buttonStyle(FilledButtonStyle())
                }
            }
        }
        .padding(.horizontal, Space.margin)
    }
}

private struct GoalCard: View {
    let stats: ReadingStats
    let today: Date
    @Environment(Preferences.self) private var preferences
    @State private var editing = false

    var body: some View {
        let unit = preferences.goalUnit
        let done = stats.total(on: today).amount(unit)
        let goal = Double(max(preferences.goalAmount, 1))
        Button { editing = true } label: {
            HStack(spacing: Space.m) {
                ZStack {
                    ProgressRing(fraction: done / goal, lineWidth: 7).frame(width: 64, height: 64)
                    if done >= goal { Image(systemName: "checkmark").font(.title3.weight(.semibold)).foregroundStyle(Palette.accent) } else {
                        Text(Int(done), format: .number).font(.literary(.title3, .semibold)).monospacedDigit()
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(headline(done, goal)).font(.literary(.headline, .semibold))
                    Text("\(Int(done)) of \(preferences.goalText) today").font(.subheadline).foregroundStyle(Palette.inkSoft)
                    WeekDots(days: stats.days(7, endingOn: today), unit: unit, goal: goal).padding(.top, 4)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(Palette.ink)
            .leaf()
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Changes your daily goal")
        .padding(.horizontal, Space.margin)
        .sheet(isPresented: $editing) { GoalSheet() }
    }

    private func headline(_ done: Double, _ goal: Double) -> String {
        if done >= goal { return "That’s today’s reading done" }
        return done >= 1 ? "Nicely under way" : "A few pages is plenty"
    }
}

private struct WeekDots: View {
    let days: [DayTotal]
    let unit: GoalUnit
    let goal: Double

    var body: some View {
        HStack(spacing: 7) {
            ForEach(days) { day in
                let amount = day.amount(unit)
                Circle()
                    .fill(amount >= goal ? Palette.accent : amount >= 1 ? Palette.accent.opacity(0.4) : .clear)
                    .overlay { Circle().strokeBorder(amount >= 1 ? .clear : Palette.rule, lineWidth: 1.5) }
                    .frame(width: 11, height: 11)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Read on \(days.filter { $0.amount(unit) >= 1 }.count) of the last 7 days")
    }
}

struct GoalSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    Text("Choose an amount you could manage on a busy day. Nothing is lost when you miss one.").foregroundStyle(Palette.inkSoft)
                    GoalControls()
                }
                .padding(Space.margin)
            }
            .navigationTitle("Daily goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .paper()
        }
        .presentationDetents([.medium])
    }
}

/// Shared by onboarding, Home and Settings.
struct GoalControls: View {
    @Environment(Preferences.self) private var preferences
    private let choices = [5, 10, 15, 20, 30, 60]

    var body: some View {
        @Bindable var preferences = preferences
        VStack(alignment: .leading, spacing: Space.l) {
            Picker("Measure in", selection: $preferences.goalUnit) { ForEach(GoalUnit.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Text(preferences.goalAmount, format: .number).font(.system(size: 64, weight: .semibold, design: .serif)).monospacedDigit().contentTransition(.numericText(value: Double(preferences.goalAmount)))
                Text("\(preferences.goalUnit.title.lowercased()) a day").font(.title3).foregroundStyle(Palette.inkSoft)
            }
            .accessibilityElement(children: .combine)
            FlowLayout {
                ForEach(choices, id: \.self) { n in ChoiceChip(title: "\(n)", isOn: preferences.goalAmount == n) { preferences.goalAmount = n } }
            }
            Stepper("Adjust", value: $preferences.goalAmount, in: 1 ... 240)
        }
    }
}

/// A verbatim passage from a book in the catalogue, always with its source.
private struct InsightCard: View {
    let today: Date
    @Environment(CatalogService.self) private var catalog
    @Environment(LibraryService.self) private var library
    @State private var keptID: String?

    var body: some View {
        if let insight = catalog.index.insight(on: today) {
            VStack(alignment: .leading, spacing: Space.m) {
                Text("Today’s passage").font(.subheadline.weight(.medium)).foregroundStyle(Palette.inkSoft)
                Text(insight.text).font(.literary(.title2)).lineSpacing(6).textSelection(.enabled)
                HStack(spacing: Space.xs) {
                    if let item = catalog.book(insight.bookID) {
                        NavigationLink(value: Route.catalog(item)) { Text(attribution(insight)).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading).foregroundStyle(Palette.accent).frame(minHeight: 44) }
                    } else { Text(insight.source).font(.subheadline) }
                    Spacer()
                    Button(keptID == insight.id ? "Kept" : "Keep in notebook", systemImage: keptID == insight.id ? "checkmark" : "quote.opening") {
                        library.annotate(.quote, text: insight.text, in: nil, attribution: attribution(insight))
                        withAnimation(Motion.quick) { keptID = insight.id }
                        Haptics.success()
                    }
                    .labelStyle(.iconOnly).frame(width: 44, height: 44).disabled(keptID == insight.id)
                    ShareLink(item: "“\(insight.text)”\n\(attribution(insight))").labelStyle(.iconOnly).frame(width: 44, height: 44)
                }
            }
            .marginRule(width: 3)
            .padding(.horizontal, Space.margin)
        }
    }

    /// Author, book, and the chapter it comes from.
    private func attribution(_ insight: DailyInsight) -> String {
        guard let item = catalog.book(insight.bookID) else { return insight.source }
        return ([item.author, item.title] + (insight.source == item.title ? [] : [insight.source])).joined(separator: ", ")
    }
}

private struct BookOfTheDay: View {
    let item: CatalogBook

    var body: some View {
        NavigationLink(value: Route.catalog(item)) {
            HStack(alignment: .top, spacing: Space.l) {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Book of the day").font(.subheadline.weight(.medium)).opacity(0.85)
                    Text(item.title).font(.literary(.title2, .semibold)).lineLimit(4)
                    Text(item.author).font(.subheadline).opacity(0.85)
                    Text(item.why ?? item.summary).font(.subheadline).lineLimit(4).opacity(0.9).padding(.top, 2)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                CoverView(info: item.cover, width: 92)
            }
            .foregroundStyle(item.subject.foil)
            .padding(Space.l)
            .background {
                item.subject.cloth
                LinearGradient(colors: [.white.opacity(0.08), .black.opacity(0.22)], startPoint: .top, endPoint: .bottom)
            }
            .clipShape(.rect(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .coverSource(item.id)
        .padding(.horizontal, Space.margin)
    }
}
