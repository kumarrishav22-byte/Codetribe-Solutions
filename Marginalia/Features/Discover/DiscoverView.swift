import SwiftData
import SwiftUI

struct DiscoverView: View {
    @Query private var books: [Book]
    @Environment(CatalogService.self) private var catalog
    @Environment(Preferences.self) private var preferences
    @Environment(Router.self) private var router

    var body: some View {
        let owned = Set(books.compactMap(\.catalogID))
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                features
                Block("Subjects") { subjects }
                Block("For you") {
                    CatalogShelf(items: catalog.index.recommendations(interests: preferences.interests, readingHistory: books.filter { $0.status != .none }.map(\.subject), excluding: owned))
                }
                PopularShelf()
                Block("Reading paths", detail: "Books in an order that builds") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: Space.m, alignment: .top)], spacing: Space.m) {
                        ForEach(catalog.index.paths) { PathCard(path: $0, finished: books.finishedIDs) }
                    }
                    .padding(.horizontal, Space.margin)
                }
                Block("Authors", action: ("See all", { router.push(.authors) })) { authors }
                if !catalog.discovered.isEmpty {
                    Block("Recently discovered", detail: "Titles you opened from the public catalogues") { CatalogShelf(items: catalog.discovered, width: 96) }
                }
            }
            .padding(.vertical, Space.m)
        }
        .navigationTitle("Discover")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Search", systemImage: "magnifyingglass") { router.tab = .search } } }
        .paper()
    }

    /// Collections, with covers that slide against the card as it crosses the screen.
    private var features: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: Space.m) {
                ForEach(catalog.index.features) { feature in
                    NavigationLink(value: Route.feature(feature.id)) { FeatureCard(feature: feature) }
                        .buttonStyle(PressableStyle())
                        .containerRelativeFrame(.horizontal) { width, _ in min(width - 28, 420) } // The margins are already taken off; this leaves the next card in view.
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, Space.margin, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .frame(height: 300)
    }

    private var subjects: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 156), spacing: Space.m)], spacing: Space.m) {
            ForEach(Subject.allCases) { subject in
                NavigationLink(value: Route.subject(subject)) {
                    HStack(spacing: 0) {
                        // A strip of the shelf's binding cloth.
                        subject.cloth.frame(width: 10)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(subject.title).font(.literary(.headline, .semibold)).foregroundStyle(Palette.ink)
                            Text(subject.blurb).font(.caption).foregroundStyle(Palette.inkSoft).lineLimit(3)
                        }
                        .multilineTextAlignment(.leading)
                        .padding(Space.m)
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
                    .background(Palette.raised)
                    .clipShape(.rect(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(PressableStyle())
                .accessibilityIdentifier("subject-\(subject.rawValue)")
            }
        }
        .padding(.horizontal, Space.margin)
    }

    private var authors: some View {
        let picks = catalog.index.authors.sorted { $0.books.count > $1.books.count }.prefix(12)
        return ScrollView(.horizontal) {
            LazyHStack(spacing: Space.s) {
                ForEach(Array(picks)) { author in
                    NavigationLink(value: Route.author(author.name)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(author.name).font(.literary(.body, .semibold)).foregroundStyle(Palette.ink)
                            Text(author.years ?? "Dates unknown").font(.caption).foregroundStyle(Palette.inkSoft)
                        }
                        .leaf()
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .padding(.horizontal, Space.margin)
        }
        .scrollIndicators(.hidden)
    }
}

private struct FeatureCard: View {
    let feature: CollectionFeature
    @Environment(CatalogService.self) private var catalog

    var body: some View {
        let items = feature.bookIDs.compactMap { catalog.book($0) }
        // The covers are an overlay so that a wide fan can never stretch the card.
        feature.subject.cloth
            .overlay(alignment: .top) {
                HStack(spacing: -22) {
                    ForEach(Array(items.prefix(5).enumerated()), id: \.element.id) { offset, item in
                        CoverView(info: item.cover, width: 84).rotationEffect(.degrees(Double(offset) * 3 - 6)).zIndex(Double(offset))
                    }
                }
                .fixedSize()
                .padding(.top, 34)
                .scrollTransition(.interactive, axis: .horizontal) { view, phase in view.offset(x: phase.value * -70) }
                .accessibilityHidden(true)
            }
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: .center, endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(feature.title).font(.literary(.title2, .semibold))
                    Text(feature.subtitle).font(.subheadline).opacity(0.9).lineLimit(2)
                }
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
                .padding(Space.l)
            }
        .frame(height: 290)
        .clipShape(.rect(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// What people are actually downloading, straight from the public catalogues.
private struct PopularShelf: View {
    @Environment(CatalogService.self) private var catalog
    @Environment(Preferences.self) private var preferences
    @State private var items: [CatalogBook] = []
    @State private var problem: String?
    @State private var attempt = 0

    var body: some View {
        if preferences.searchesOnline {
            Block("Most read at Project Gutenberg", detail: "Free public-domain books, by downloads") {
                if !items.isEmpty { CatalogShelf(items: items) } else if let problem {
                    HStack {
                        Text(problem).font(.subheadline).foregroundStyle(Palette.inkSoft)
                        Spacer()
                        Button("Try again") { attempt += 1 }.frame(minHeight: 44)
                    }
                    .leaf()
                    .padding(.horizontal, Space.margin)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120).accessibilityLabel("Loading popular books")
                }
            }
            .task(id: attempt) {
                guard items.isEmpty else { return }
                problem = nil
                do { items = try await catalog.search("").books } catch is CancellationError {} catch { problem = error.localizedDescription }
            }
        }
    }
}

/// One shelf: the curated books first, then as much of the public domain as the reader cares to pull.
struct SubjectView: View {
    enum Order: String, CaseIterable, Identifiable {
        case curated = "Our order", title = "Title", author = "Author", oldest = "Oldest first"
        var id: String { rawValue }
    }

    let subject: Subject
    @Query private var books: [Book]
    @Environment(CatalogService.self) private var catalog
    @Environment(Preferences.self) private var preferences
    @State private var topic: String?
    @State private var order = Order.curated

    private var items: [CatalogBook] {
        let shelf = catalog.index.books(in: subject).filter { book in topic.map { book.topics.contains($0) } ?? true }
        switch order {
        case .curated: return shelf
        case .title: return shelf.sorted { $0.title.localizedCompare($1.title) == .orderedAscending }
        case .author: return shelf.sorted { $0.author.localizedCompare($1.author) == .orderedAscending }
        case .oldest: return shelf.sorted { ($0.year ?? .max) < ($1.year ?? .max) }
        }
    }

    /// Only topics that lead somewhere.
    private var topics: [String] {
        let used = Set(catalog.index.books(in: subject).flatMap(\.topics))
        return subject.topics.filter(used.contains)
    }

    var body: some View {
        let statuses = books.statuses
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.l) {
                Text(subject.blurb).font(.literary(.title3)).foregroundStyle(Palette.inkSoft).padding(.horizontal, Space.margin)
                if topics.count > 1 { ChipRow(options: [(nil, "Everything")] + topics.map { (Optional($0), $0) }, selection: $topic) }
                ForEach(items) { CatalogRow(item: $0, status: statuses[$0.id]).padding(.horizontal, Space.margin) }
                if preferences.searchesOnline, topic == nil { OnlineResults(query: "", subject: subject, title: "More from the public domain").padding(.top, Space.l) }
            }
            .padding(.vertical, Space.m)
        }
        .navigationTitle(subject.title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Sort", systemImage: "arrow.up.arrow.down") { Picker("Sort", selection: $order) { ForEach(Order.allCases) { Text($0.rawValue).tag($0) } } }
            }
        }
        .paper()
    }
}

/// A growing list of results from the public catalogues.
struct OnlineResults: View {
    let query: String
    var subject: Subject?
    let title: String
    @Query private var books: [Book]
    @Environment(CatalogService.self) private var catalog
    @State private var items: [CatalogBook] = []
    @State private var next: URL?
    @State private var isLoading = false
    @State private var problem: String?
    @State private var attempt = 0

    var body: some View {
        let statuses = books.statuses
        LazyVStack(alignment: .leading, spacing: Space.l) {
            Text(title).font(.literary(.title2, .semibold)).accessibilityAddTraits(.isHeader)
            ForEach(items) { CatalogRow(item: $0, status: statuses[$0.id]) }
            if isLoading { ProgressView().frame(maxWidth: .infinity, minHeight: 60).accessibilityLabel("Searching public catalogues") }
            if let problem {
                HStack {
                    Text(problem).font(.subheadline).foregroundStyle(Palette.inkSoft)
                    Spacer()
                    Button("Try again") { attempt += 1 }.frame(minHeight: 44)
                }
                .leaf()
            }
            if !isLoading, problem == nil {
                if next != nil { Button("Show more") { Task { await more() } }.buttonStyle(FilledButtonStyle(prominent: false, expands: true)) } else if items.isEmpty {
                    Text("Nothing more in the public catalogues.").font(.subheadline).foregroundStyle(Palette.inkSoft)
                }
            }
        }
        .padding(.horizontal, Space.margin)
        .task(id: "\(query)|\(attempt)") {
            items = []; next = nil; problem = nil; isLoading = true
            // Wait for a pause in typing.
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(450)) }
            guard !Task.isCancelled else { return }
            await load { try await catalog.search(query, subject: subject) }
        }
    }

    private func more() async {
        guard let url = next, !isLoading else { return }
        isLoading = true
        await load { try await catalog.more(url) }
    }

    private func load(_ fetch: () async throws -> RemotePage) async {
        do {
            let page = try await fetch()
            guard !Task.isCancelled else { return }
            let seen = Set(items.map(\.id))
            // The curated books are listed above, so leave them out here.
            items += page.books.filter { !seen.contains($0.id) && !$0.isCurated }
            next = page.next
            isLoading = false
        } catch is CancellationError {} catch {
            problem = error.localizedDescription
            isLoading = false
        }
    }
}

struct FeatureView: View {
    let id: String
    @Query private var books: [Book]
    @Environment(CatalogService.self) private var catalog

    var body: some View {
        let statuses = books.statuses
        if let feature = catalog.index.features.first(where: { $0.id == id }) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.l) {
                    Text(feature.subtitle).font(.literary(.title3)).foregroundStyle(Palette.inkSoft)
                    ForEach(feature.bookIDs.compactMap { catalog.book($0) }) { CatalogRow(item: $0, note: $0.why, status: statuses[$0.id]) }
                }
                .padding(Space.margin)
            }
            .navigationTitle(feature.title)
            .navigationBarTitleDisplayMode(.large)
            .paper()
        }
    }
}

/// A course of reading, drawn as stops along the margin rule.
struct PathView: View {
    let id: String
    @Query private var books: [Book]
    @Environment(CatalogService.self) private var catalog
    @Environment(LibraryService.self) private var library

    var body: some View {
        if let path = catalog.index.paths.first(where: { $0.id == id }) {
            let statuses = books.statuses
            let finished = books.finishedIDs
            let done = path.steps.filter { finished.contains($0.bookID) }.count
            let allSaved = path.steps.allSatisfy { (statuses[$0.bookID] ?? .none) != .none }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    Text(path.intent).font(.literary(.title3)).lineSpacing(4)
                    HStack(spacing: Space.m) {
                        ProgressRing(fraction: Double(done) / Double(max(path.steps.count, 1)), lineWidth: 6, colour: path.subject.tint).frame(width: 48, height: 48)
                        Text(done == 0 ? "\(path.steps.count) books, in this order" : done == path.steps.count ? "You’ve read the whole path" : "\(done) of \(path.steps.count) finished").foregroundStyle(Palette.inkSoft)
                    }
                    .accessibilityElement(children: .combine)
                    Button(allSaved ? "On your list" : "Add the path to Want to read") {
                        for step in path.steps {
                            guard let item = catalog.book(step.bookID) else { continue }
                            let book = library.add(item)
                            if book.status == .none { library.setStatus(.wantToRead, for: book) }
                        }
                        Haptics.success()
                    }
                    .buttonStyle(FilledButtonStyle(prominent: false))
                    .disabled(allSaved)
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(path.steps.enumerated()), id: \.element.id) { offset, step in
                            if let item = catalog.book(step.bookID) {
                                PathStop(number: offset + 1, isLast: offset == path.steps.count - 1, item: item, note: step.note, status: statuses[step.bookID] ?? .none, colour: path.subject.tint)
                            }
                        }
                    }
                }
                .padding(Space.margin)
            }
            .navigationTitle(path.title)
            .navigationBarTitleDisplayMode(.large)
            .paper()
        }
    }
}

private struct PathStop: View {
    let number: Int
    let isLast: Bool
    let item: CatalogBook
    let note: String
    let status: ReadingStatus
    let colour: Color

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            VStack(spacing: 0) {
                ZStack {
                    Circle().fill(status == .finished ? colour : Palette.paper)
                    Circle().strokeBorder(colour, lineWidth: 2)
                    if status == .finished { Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(Palette.paper) } else {
                        Text(number, format: .number).font(.literary(.footnote, .semibold)).foregroundStyle(Palette.ink)
                    }
                }
                .frame(width: 30, height: 30)
                if !isLast { Rectangle().fill(colour.opacity(status == .finished ? 1 : 0.35)).frame(width: 2).frame(maxHeight: .infinity) }
            }
            .accessibilityLabel("Step \(number)")
            CatalogRow(item: item, note: note, status: status).padding(.bottom, Space.l)
        }
    }
}

struct AuthorsView: View {
    @Environment(CatalogService.self) private var catalog
    @State private var query = ""

    private var authors: [AuthorEntry] {
        query.isEmpty ? catalog.index.authors : TextMatch.rank(catalog.index.authors, query: query) { [($0.name, 1)] }
    }

    var body: some View {
        List(authors) { author in
            NavigationLink(value: Route.author(author.name)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(author.name).font(.literary(.body, .semibold))
                    Text([author.years, "\(author.books.count) \(author.books.count == 1 ? "book" : "books")"].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(Palette.inkSoft)
                }
            }
            .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .overlay { if authors.isEmpty { ContentUnavailableView.search(text: query) } }
        .searchable(text: $query, prompt: "Find an author")
        .navigationTitle("Authors")
        .paper()
    }
}

struct AuthorView: View {
    let name: String
    @Query private var books: [Book]
    @Environment(CatalogService.self) private var catalog
    @Environment(Preferences.self) private var preferences

    var body: some View {
        let author = catalog.index.authors.first { $0.name == name }
        let statuses = books.statuses
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.l) {
                if let years = author?.years { Text(years).foregroundStyle(Palette.inkSoft).padding(.horizontal, Space.margin) }
                ForEach(author?.books ?? []) { CatalogRow(item: $0, note: $0.why, status: statuses[$0.id]).padding(.horizontal, Space.margin) }
                if preferences.searchesOnline { OnlineResults(query: name, title: "More by or about this author").padding(.top, Space.l) }
            }
            .padding(.vertical, Space.m)
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.large)
        .paper()
    }
}
