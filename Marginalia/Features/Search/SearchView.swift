import SwiftData
import SwiftUI

/// Searches everything the app knows, on the device first and then online.
struct SearchView: View {
    enum Scope: String, CaseIterable, Identifiable {
        case all = "Everything", books = "Books", authors = "Authors", subjects = "Subjects", paths = "Paths", highlights = "Highlights", notes = "Notes"
        var id: String { rawValue }
    }

    @Query private var library: [Book]
    @Query private var marks: [Annotation]
    @Query private var takeaways: [Takeaway]
    @Query private var journal: [JournalEntry]
    @Environment(CatalogService.self) private var catalog
    @Environment(Preferences.self) private var preferences
    @Environment(Router.self) private var router
    @AppStorage("recentSearches") private var recentText = ""
    @State private var scope = Scope.all
    @State private var opened: Annotation?

    private var query: String { router.searchText.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var recent: [String] { recentText.split(separator: "\n").map(String.init) }

    var body: some View {
        @Bindable var router = router
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.xl) {
                if query.isEmpty { suggestions } else {
                    ChipRow(options: Scope.allCases.map { ($0, $0.rawValue) }, selection: $scope)
                    results
                }
            }
            .padding(.vertical, Space.m)
        }
        .scrollDismissesKeyboard(.immediately)
        .searchable(text: $router.searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Books, authors, notes")
        .autocorrectionDisabled()
        .onSubmit(of: .search, remember)
        .navigationTitle("Search")
        .paper()
        .sheet(item: $opened) { MarkSheet(mark: $0) }
    }

    private func remember() {
        guard !query.isEmpty else { return }
        recentText = ([query] + recent.filter { $0.caseInsensitiveCompare(query) != .orderedSame }).prefix(8).joined(separator: "\n")
    }

    @ViewBuilder private var suggestions: some View {
        if !recent.isEmpty {
            Block("Recent", action: ("Clear", { recentText = "" })) {
                FlowLayout { ForEach(recent, id: \.self) { text in ChoiceChip(title: text, symbol: "clock", isOn: false) { router.searchText = text } } }.padding(.horizontal, Space.margin)
            }
        }
        Block("Try a topic") {
            let topics = Subject.allCases.compactMap(\.topics.first)
            FlowLayout { ForEach(topics, id: \.self) { text in ChoiceChip(title: text, isOn: false) { router.searchText = text } } }.padding(.horizontal, Space.margin)
        }
    }

    @ViewBuilder private var results: some View {
        let mine = TextMatch.rank(library, query: query) { [($0.title, 10), ($0.author, 8), ($0.subject.title, 3)] }
        let ownedIDs = Set(mine.compactMap(\.catalogID))
        let found = catalog.index.search(query).filter { !ownedIDs.contains($0.id) }
        let authors = TextMatch.rank(catalog.index.authors, query: query) { [($0.name, 1)] }
        let subjects = TextMatch.rank(Subject.allCases, query: query) { [($0.title, 5), ($0.topics.joined(separator: " "), 3), ($0.blurb, 1)] }
        let paths = TextMatch.rank(catalog.index.paths, query: query) { [($0.title, 5), ($0.subtitle, 2), ($0.intent, 1)] }
        let highlights = TextMatch.rank(marks.filter { $0.kind != .bookmark }, query: query) { [($0.text, 3), ($0.sourceLine, 1)] }
        let notes = TextMatch.rank(marks.filter { !$0.note.isEmpty }, query: query) { [($0.note, 1)] }
        let kept = TextMatch.rank(takeaways, query: query) { [($0.text, 1)] }
        let entries = TextMatch.rank(journal, query: query) { [($0.title, 3), ($0.body, 1)] }

        if shows(.books), !mine.isEmpty { Block("In your library") { rows { ForEach(mine.prefix(limit)) { LibraryRow(book: $0) } } } }
        if shows(.books), !found.isEmpty { Block("In the collection") { rows { ForEach(found.prefix(limit)) { CatalogRow(item: $0) } } } }
        if shows(.authors), !authors.isEmpty {
            Block("Authors") { rows { ForEach(authors.prefix(limit)) { a in link(.author(a.name), a.name, a.years ?? "") } } }
        }
        if shows(.subjects), !subjects.isEmpty {
            Block("Subjects") { rows { ForEach(subjects) { s in link(.subject(s), s.title, s.blurb) } } }
        }
        if shows(.paths), !paths.isEmpty {
            Block("Reading paths") { rows { ForEach(paths) { p in link(.path(p.id), p.title, p.subtitle) } } }
        }
        if shows(.highlights), !highlights.isEmpty {
            Block("Highlights and quotations") { rows { ForEach(highlights.prefix(limit)) { mark in Button { opened = mark } label: { MarkRow(mark: mark) }.buttonStyle(.plain) } } }
        }
        if shows(.notes), !(notes.isEmpty && kept.isEmpty && entries.isEmpty) {
            Block("Notes") {
                rows {
                    ForEach(notes.prefix(limit)) { mark in Button { opened = mark } label: { MarkRow(mark: mark) }.buttonStyle(.plain) }
                    ForEach(kept.prefix(limit)) { item in Text(item.text).font(.literary(.body)).marginRule() }
                    ForEach(entries.prefix(limit)) { entry in NavigationLink(value: Route.journal(entry.id)) { JournalRow(entry: entry) }.buttonStyle(PressableStyle()) }
                }
            }
        }
        if scope == .all || scope == .books {
            if preferences.searchesOnline {
                if query.count >= 3 { OnlineResults(query: query, title: "In the public catalogues") }
            } else {
                Text(CatalogError.searchDisabled.localizedDescription).font(.footnote).foregroundStyle(Palette.inkSoft).padding(.horizontal, Space.margin)
            }
        } else if isEmpty(authors: authors.count, subjects: subjects.count, paths: paths.count, highlights: highlights.count, notes: notes.count + kept.count + entries.count) {
            ContentUnavailableView.search(text: query)
        }
    }

    private func isEmpty(authors: Int, subjects: Int, paths: Int, highlights: Int, notes: Int) -> Bool {
        switch scope {
        case .all, .books: false
        case .authors: authors == 0
        case .subjects: subjects == 0
        case .paths: paths == 0
        case .highlights: highlights == 0
        case .notes: notes == 0
        }
    }

    private var limit: Int { scope == .all ? 5 : 60 }
    private func shows(_ s: Scope) -> Bool { scope == .all || scope == s }

    private func rows(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Space.m) { content() }.padding(.horizontal, Space.margin)
    }

    private func link(_ route: Route, _ title: String, _ detail: String) -> some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.literary(.body, .semibold)).foregroundStyle(Palette.ink)
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(Palette.inkSoft) }
            }
            .multilineTextAlignment(.leading)
            .leaf()
        }
        .buttonStyle(PressableStyle())
    }
}
