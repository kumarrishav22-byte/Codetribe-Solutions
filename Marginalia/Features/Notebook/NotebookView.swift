import SwiftData
import SwiftUI

struct NotebookView: View {
    enum Page: String, CaseIterable, Identifiable {
        case passages = "Passages", takeaways = "Takeaways", actions = "Actions", journal = "Journal"
        var id: String { rawValue }
    }

    @Query(sort: \Annotation.createdAt, order: .reverse) private var marks: [Annotation]
    @Environment(LibraryService.self) private var library
    @Environment(Router.self) private var router
    @State private var page = Page.passages
    @State private var query = ""
    @State private var reviewing = false
    @State private var addingQuote = false
    @State private var export: PendingExport?

    private var due: [Annotation] {
        marks.filter { $0.kind != .bookmark && !$0.text.isEmpty && $0.reviewDue <= .now }.sorted { $0.reviewDue < $1.reviewDue }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                if page == .passages, query.isEmpty, !due.isEmpty { reviewCard }
                ChipRow(options: Page.allCases.map { ($0, $0.rawValue) }, selection: $page)
                switch page {
                case .passages: PassageList(query: query)
                case .takeaways: TakeawayList(query: query)
                case .actions: ActionList(query: query)
                case .journal: JournalList(query: query)
                }
            }
            .padding(.vertical, Space.m)
            .animation(Motion.settle, value: page)
        }
        .scrollDismissesKeyboard(.interactively)
        .searchable(text: $query, prompt: "Search your notebook")
        .navigationTitle("Notebook")
        .toolbar { toolbar }
        .paper()
        .fullScreenCover(isPresented: $reviewing) { ReviewView(marks: Array(due.prefix(12))) }
        .sheet(isPresented: $addingQuote) { QuoteSheet() }
        .fileExporter(isPresented: Binding { export != nil } set: { if !$0 { export = nil } }, document: export?.file, contentType: export?.format.type ?? .plainText, defaultFilename: "Marginalia notes") { result in
            if case let .failure(error) = result { router.message = error.localizedDescription }
            export = nil
        }
    }

    private var reviewCard: some View {
        Button { reviewing = true } label: {
            HStack(spacing: Space.m) {
                Image(systemName: "arrow.trianglehead.counterclockwise").font(.title2).foregroundStyle(Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Revisit what you marked").font(.literary(.headline, .semibold))
                    Text("\(due.count) \(due.count == 1 ? "passage is" : "passages are") ready to read again").font(.subheadline).foregroundStyle(Palette.inkSoft)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Palette.inkSoft)
            }
            .foregroundStyle(Palette.ink)
            .leaf()
        }
        .buttonStyle(PressableStyle())
        .padding(.horizontal, Space.margin)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Menu("Add", systemImage: "plus") {
                Button("Journal entry", systemImage: "square.and.pencil") {
                    let entry = JournalEntry()
                    library.context.insert(entry)
                    library.save()
                    router.push(.journal(entry.id))
                }
                Button("Quotation", systemImage: "quote.opening") { addingQuote = true }
            }
            .accessibilityIdentifier("notebook-add")
            Menu("Export", systemImage: "square.and.arrow.up") {
                ForEach(NotesExport.Format.allCases) { format in Button(format.title) { export(as: format) } }
            }
        }
    }

    private func export(as format: NotesExport.Format) {
        let books = library.exportedBooks()
        guard !books.isEmpty else { router.message = "There’s nothing in your notebook to export yet."; return }
        do { export = PendingExport(file: ExportFile(data: try NotesExport.render(books, as: format, exportedOn: .now)), format: format) } catch { router.message = error.localizedDescription }
    }

    private struct PendingExport { var file: ExportFile; var format: NotesExport.Format }
}

/// Highlights, notes and quotations, gathered by book, by subject or by day.
private struct PassageList: View {
    enum Grouping: String, CaseIterable, Identifiable {
        case book = "By book", subject = "By subject", date = "By month"
        var id: String { rawValue }
    }

    let query: String
    @Query(sort: \Annotation.createdAt, order: .reverse) private var marks: [Annotation]
    @Environment(LibraryService.self) private var library
    @Environment(Router.self) private var router
    @AppStorage("notebookGrouping") private var grouping = Grouping.book
    @State private var quotesOnly = false
    @State private var opened: Annotation?

    private var shown: [Annotation] {
        let kept = marks.filter { $0.kind != .bookmark && (!quotesOnly || $0.kind == .quote) }
        guard !query.isEmpty else { return kept }
        return TextMatch.rank(kept, query: query) { [($0.text, 5), ($0.note, 5), ($0.sourceLine, 3), ($0.chapter ?? "", 1)] }
    }

    private var groups: [(title: String, marks: [Annotation])] {
        var order: [String] = []
        var buckets: [String: [Annotation]] = [:]
        for mark in shown {
            let key: String = switch grouping {
            case .book: mark.sourceLine.isEmpty ? "Unattributed" : mark.sourceLine
            case .subject: mark.book?.subject.title ?? "Everything else"
            case .date: mark.createdAt.formatted(.dateTime.month(.wide).year())
            }
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(mark)
        }
        return order.map { key in
            let items = buckets[key] ?? []
            return (key, grouping == .book && query.isEmpty ? items.sorted { $0.progress < $1.progress } : items)
        }
    }

    var body: some View {
        if shown.isEmpty, query.isEmpty, !quotesOnly {
            EmptyNote(title: "Your margins are clean", message: "Select a passage while reading to highlight it, add a note or save it as a quotation. It will be kept here.", symbol: "highlighter")
        } else {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack {
                    Picker("Group", selection: $grouping) { ForEach(Grouping.allCases) { Text($0.rawValue).tag($0) } }.labelsHidden()
                    Spacer()
                    Toggle("Quotations only", isOn: $quotesOnly.animation(Motion.settle)).toggleStyle(.button).font(.subheadline)
                }
                if shown.isEmpty {
                    if query.isEmpty { EmptyNote(title: "No quotations yet", message: "Choose Save quote when you select a passage.", symbol: "quote.opening") } else { ContentUnavailableView.search(text: query) }
                }
                ForEach(groups, id: \.title) { group in
                    VStack(alignment: .leading, spacing: Space.m) {
                        Text(group.title).font(.literary(.title3, .semibold)).accessibilityAddTraits(.isHeader)
                        ForEach(group.marks) { mark in
                            Button { opened = mark } label: { MarkRow(mark: mark, showsSource: grouping != .book) }
                                .buttonStyle(.plain)
                                .contextMenu { menu(mark) }
                        }
                    }
                }
            }
            .padding(.horizontal, Space.margin)
            .sheet(item: $opened) { MarkSheet(mark: $0) }
        }
    }

    @ViewBuilder private func menu(_ mark: Annotation) -> some View {
        if let book = mark.book, book.isDownloaded { Button("Open in the book", systemImage: "book") { router.read(book, at: mark.locator) } }
        ShareLink(item: "“\(mark.text)”\n\(mark.sourceLine)")
        Button("Delete", systemImage: "trash", role: .destructive) { library.delete(mark) }
    }
}

private struct TakeawayList: View {
    let query: String
    @Query(sort: \Takeaway.createdAt, order: .reverse) private var takeaways: [Takeaway]
    @Environment(LibraryService.self) private var library

    var body: some View {
        let shown = query.isEmpty ? takeaways : TextMatch.rank(takeaways, query: query) { [($0.text, 2), ($0.book?.title ?? "", 1)] }
        if shown.isEmpty {
            if query.isEmpty { EmptyNote(title: "No takeaways yet", message: "Write down the one or two ideas you want to keep from a book, on its page or when you finish it.", symbol: "sparkle") } else { ContentUnavailableView.search(text: query) }
        } else {
            LazyVStack(alignment: .leading, spacing: Space.l) {
                ForEach(shown) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.text).font(.literary(.title3)).lineSpacing(3)
                        if let book = item.book { NavigationLink(value: Route.book(book.id)) { Text(book.title).font(.caption).foregroundStyle(Palette.accent).frame(minHeight: 30) } }
                    }
                    .marginRule()
                    .contextMenu { Button("Delete", systemImage: "trash", role: .destructive) { library.delete(item) } }
                }
            }
            .padding(.horizontal, Space.margin)
        }
    }
}

private struct ActionList: View {
    let query: String
    @Query(sort: \ActionPoint.createdAt, order: .reverse) private var actions: [ActionPoint]
    @Environment(LibraryService.self) private var library
    @State private var text = ""

    var body: some View {
        let shown = query.isEmpty ? actions : TextMatch.rank(actions, query: query) { [($0.text, 3), ($0.outcome, 2), ($0.book?.title ?? "", 1)] }
        VStack(alignment: .leading, spacing: Space.m) {
            if query.isEmpty { AddLine(prompt: "Something to try this week", text: $text) { library.addAction($0, book: nil) } }
            ForEach(shown.filter { $0.completedAt == nil }) { ActionRow(action: $0, showsBook: true) }
            let done = shown.filter { $0.completedAt != nil }
            if !done.isEmpty {
                Text("Done").font(.headline).padding(.top, Space.m)
                ForEach(done) { ActionRow(action: $0, showsBook: true) }
            }
            if shown.isEmpty {
                if query.isEmpty { EmptyNote(title: "Turn reading into doing", message: "Add one small action. When you’ve tried it, tick it off and note what happened.", symbol: "checklist") } else { ContentUnavailableView.search(text: query) }
            }
        }
        .padding(.horizontal, Space.margin)
    }
}

/// An idea to try, and afterwards, what came of it.
struct ActionRow: View {
    @Bindable var action: ActionPoint
    var showsBook = false
    @Environment(LibraryService.self) private var library

    var body: some View {
        HStack(alignment: .top, spacing: Space.s) {
            Button {
                withAnimation(Motion.settle) { action.completedAt = action.completedAt == nil ? .now : nil }
                library.save()
                Haptics.success()
            } label: {
                Image(systemName: action.completedAt == nil ? "circle" : "checkmark.circle.fill").font(.title2).foregroundStyle(Palette.accent).frame(width: 44, height: 44).contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(action.completedAt == nil ? "Mark as done" : "Mark as not done")
            VStack(alignment: .leading, spacing: 6) {
                Text(action.text).strikethrough(action.completedAt != nil, color: Palette.inkSoft).padding(.top, 11)
                if !action.origin.isEmpty { Text(action.origin).font(.literary(.footnote)).foregroundStyle(Palette.inkSoft).lineLimit(3) }
                if showsBook, let title = action.book?.title { Text(title).font(.caption).foregroundStyle(Palette.inkSoft) }
                if action.completedAt != nil {
                    TextField("What happened?", text: $action.outcome, axis: .vertical).font(.subheadline).onSubmit { library.save() }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(Space.s)
        .background(Palette.raised, in: .rect(cornerRadius: 14))
        .contextMenu { Button("Delete", systemImage: "trash", role: .destructive) { library.delete(action) } }
    }
}

private struct JournalList: View {
    let query: String
    @Query(sort: \JournalEntry.createdAt, order: .reverse) private var entries: [JournalEntry]

    var body: some View {
        let shown = query.isEmpty ? entries : TextMatch.rank(entries, query: query) { [($0.title, 4), ($0.body, 2), ($0.book?.title ?? "", 1)] }
        if shown.isEmpty {
            if query.isEmpty { EmptyNote(title: "Think on paper", message: "Your journal is private and lives with your library. Tap plus to write the first entry.", symbol: "square.and.pencil") } else { ContentUnavailableView.search(text: query) }
        } else {
            LazyVStack(spacing: Space.m) {
                ForEach(shown) { entry in NavigationLink(value: Route.journal(entry.id)) { JournalRow(entry: entry) }.buttonStyle(PressableStyle()) }
            }
            .padding(.horizontal, Space.margin)
        }
    }
}

struct JournalRow: View {
    let entry: JournalEntry
    var showsBook = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !entry.title.isEmpty { Text(entry.title).font(.literary(.headline, .semibold)).lineLimit(2) }
            Text(entry.body.isEmpty ? "Empty entry" : entry.body).font(.literary(.body)).lineLimit(3)
            Text([entry.createdAt.formatted(date: .abbreviated, time: .omitted), showsBook ? entry.book?.title : nil].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(Palette.inkSoft).lineLimit(1)
        }
        .foregroundStyle(Palette.ink)
        .multilineTextAlignment(.leading)
        .leaf()
    }
}

struct JournalEditor: View {
    @Query private var matches: [JournalEntry]
    init(id: UUID) { _matches = Query(filter: #Predicate<JournalEntry> { $0.id == id }) }

    var body: some View {
        if let entry = matches.first { JournalPage(entry: entry) } else { Palette.paper.ignoresSafeArea() }
    }
}

private struct JournalPage: View {
    @Bindable var entry: JournalEntry
    @Query(sort: \Book.title) private var books: [Book]
    @Environment(LibraryService.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsDelete = false
    @State private var deleted = false
    @FocusState private var writing: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                Text(entry.createdAt, format: .dateTime.weekday(.wide).day().month(.wide).year()).font(.subheadline).foregroundStyle(Palette.inkSoft)
                TextField("Title", text: $entry.title, axis: .vertical).font(.literary(.title, .semibold))
                TextField("What are you thinking about?", text: $entry.body, axis: .vertical).font(.literary(.body)).lineSpacing(6).lineLimit(12...).focused($writing).accessibilityIdentifier("journal-body")
            }
            .padding(Space.margin)
        }
        .scrollDismissesKeyboard(.interactively)
        .keyboardDone()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu("Related book", systemImage: entry.book == nil ? "book.closed" : "book.closed.fill") {
                    Button("No book") { entry.book = nil }
                    ForEach(books) { book in Button { entry.book = book } label: { if entry.book?.id == book.id { Label(book.title, systemImage: "checkmark") } else { Text(book.title) } } }
                }
                Button("Delete", systemImage: "trash", role: .destructive) { confirmsDelete = true }
            }
        }
        .confirmationDialog("Delete this entry?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { deleted = true; dismiss(); library.delete(entry) }
        }
        .paper()
        .onAppear { if entry.body.isEmpty { writing = true } }
        .onChange(of: entry.body) { entry.editedAt = .now }
        .onDisappear {
            guard !deleted else { return }
            // An entry nobody wrote in is not worth keeping.
            if entry.title.isEmpty, entry.body.isEmpty { library.delete(entry) } else { library.save() }
        }
    }
}

/// A quotation from anywhere: a paper book, a talk, a letter.
private struct QuoteSheet: View {
    @Environment(LibraryService.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var source = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("Quotation", text: $text, axis: .vertical).font(.literary(.body)).lineLimit(4...)
                TextField("Who said it, and where", text: $source)
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("New quotation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        library.annotate(.quote, text: text.trimmingCharacters(in: .whitespacesAndNewlines), in: nil, attribution: source.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .paper()
        }
        .presentationDetents([.medium, .large])
    }
}

/// Saved passages, one at a time. Each answer decides when a passage should return.
struct ReviewView: View {
    let marks: [Annotation]
    @Environment(LibraryService.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position = 0
    @State private var queue: [Annotation] = []

    var body: some View {
        VStack(spacing: Space.l) {
            HStack {
                Text(position < queue.count ? "\(position + 1) of \(queue.count)" : "").font(.subheadline).monospacedDigit().foregroundStyle(Palette.inkSoft)
                Spacer()
                Button("Close", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly).frame(width: 44, height: 44)
            }
            if position < queue.count { card(queue[position]) } else if !queue.isEmpty { finished }
        }
        .padding(Space.margin)
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .paper()
        // Answering changes what is due, so keep the list that was there at the start.
        .onAppear { if queue.isEmpty { queue = marks } }
    }

    private func card(_ mark: Annotation) -> some View {
        VStack(spacing: Space.l) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    Text(mark.text).font(.literary(.title2)).lineSpacing(7)
                    if !mark.note.isEmpty { Text(mark.note).font(.body) }
                    Text(mark.sourceLine).font(.subheadline).foregroundStyle(Palette.inkSoft)
                }
                .marginRule(Color(hex: mark.colour.hex), width: 3)
                .padding(.vertical, Space.l)
            }
            .id(mark.id)
            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
            Text("Does it still speak to you?").font(.literary(.headline, .semibold))
            HStack(spacing: Space.m) {
                Button("Show me soon") { answer(mark, .soon) }.buttonStyle(FilledButtonStyle(prominent: false, expands: true))
                Button("I know this one") { answer(mark, .later) }.buttonStyle(FilledButtonStyle(expands: true))
            }
        }
    }

    private var finished: some View {
        VStack(spacing: Space.m) {
            Spacer()
            EmptyNote(title: "That’s everything for now", message: "Passages you know well will wait longer before they return.", symbol: "checkmark.circle")
            Button("Done") { dismiss() }.buttonStyle(FilledButtonStyle())
            Spacer()
        }
    }

    private func answer(_ mark: Annotation, _ response: ReviewSchedule.Response) {
        library.review(mark, response)
        Haptics.tap()
        withAnimation(Motion.settle) { position += 1 }
    }
}
