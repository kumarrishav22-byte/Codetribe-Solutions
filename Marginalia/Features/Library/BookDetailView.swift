import SwiftData
import SwiftUI

/// One page for every book, whether it is only in the catalogue or already on the reader's shelf.
struct BookDetailView: View {
    private let given: CatalogBook?
    @Query private var matches: [Book]
    @Environment(CatalogService.self) private var catalog

    init(catalog item: CatalogBook) {
        given = item
        let id = item.id
        _matches = Query(filter: #Predicate<Book> { $0.catalogID == id }, sort: \.addedAt)
    }

    init(bookID: UUID) {
        given = nil
        _matches = Query(filter: #Predicate<Book> { $0.id == bookID })
    }

    var body: some View {
        let book = matches.first
        let item = given ?? book?.catalogID.flatMap { catalog.book($0) }
        if item != nil || book != nil {
            BookDetail(item: item, book: book).task { if let given { catalog.remember(given) } }
        } else {
            EmptyNote(title: "No longer in your library", message: "This book has been removed.").frame(maxHeight: .infinity).paper()
        }
    }
}

private struct BookDetail: View {
    let item: CatalogBook?
    let book: Book?
    @Environment(CatalogService.self) private var catalog
    @Environment(LibraryService.self) private var library
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var origin: CGRect?
    @State private var showsWholeSummary = false
    @State private var editing = false
    @State private var confirmsDelete = false
    @State private var shelving = false

    private var cover: CoverInfo { book?.cover ?? item!.cover }
    private var title: String { book?.title ?? item?.title ?? "" }
    private var author: String { book?.author ?? item?.author ?? "" }
    private var subject: Subject { book?.subject ?? item?.subject ?? .literature }
    private var summary: String { item?.summary ?? book?.summary ?? "" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                hero
                VStack(alignment: .leading, spacing: Space.xl) {
                    if let why = item?.why {
                        VStack(alignment: .leading, spacing: Space.s) {
                            Text("Why read it").font(.headline)
                            Text(why).font(.literary(.title3)).lineSpacing(4).marginRule()
                        }
                    }
                    if !summary.isEmpty { about }
                }
                .padding(.horizontal, Space.margin)
                if let book { BookNotes(book: book) }
                onPaths
                details
                similar
            }
            .padding(.bottom, Space.xl)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .paper()
        .sheet(isPresented: $editing) { if let book { EditBookSheet(book: book) } }
        .sheet(isPresented: $shelving) { if let book { ShelvesSheet(book: book) } }
        .confirmationDialog("Remove “\(title)” from your library?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Remove book and its notes", role: .destructive) {
                guard let book else { return }
                dismiss()
                library.delete(book)
            }
        } message: { Text("Its file, highlights and takeaways are deleted. Journal entries, actions and reading history are kept.") }
    }

    // MARK: Hero

    private var hero: some View {
        VStack(spacing: Space.m) {
            CoverView(info: cover, width: 176)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { origin = $0 }
                .visualEffect { view, proxy in
                    // The cover lags slightly behind the page as it scrolls away.
                    let y = proxy.frame(in: .scrollView).minY
                    return view.offset(y: y < 0 ? -y * 0.25 : 0).scaleEffect(y > 0 ? 1 + y / 1400 : 1, anchor: .bottom)
                }
                .padding(.top, Space.l)
            VStack(spacing: 6) {
                Text(title).font(.literary(.title, .semibold)).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                if !author.isEmpty { authorLine }
                if let translator = item?.translator { Text("Translated by \(translator)").font(.footnote).foregroundStyle(Palette.inkSoft) }
            }
            BookActions(item: item, book: book, origin: origin).padding(.top, Space.s)
        }
        .padding(.horizontal, Space.margin)
        .padding(.bottom, Space.l)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) {
            LinearGradient(colors: [subject.tint.opacity(0.28), subject.tint.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: 420)
                .padding(.top, -180)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var authorLine: some View {
        let known = catalog.index.authors.contains { $0.name == author }
        if known {
            NavigationLink(value: Route.author(author)) { Text(author).font(.body).foregroundStyle(Palette.accent).frame(minHeight: 32) }
        } else {
            Text(author).font(.body).foregroundStyle(Palette.inkSoft)
        }
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("About this book").font(.headline)
            Text(summary).lineSpacing(3).lineLimit(showsWholeSummary ? nil : 6)
            if summary.count > 320 {
                Button(showsWholeSummary ? "Show less" : "Show more") { withAnimation(Motion.settle) { showsWholeSummary.toggle() } }
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
            }
        }
    }

    // MARK: Around the book

    @ViewBuilder private var onPaths: some View {
        let paths = item.map { catalog.index.paths(containing: $0.id) } ?? []
        if !paths.isEmpty {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("On these reading paths").font(.headline)
                ForEach(paths) { path in
                    NavigationLink(value: Route.path(path.id)) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(path.title).font(.literary(.body, .semibold))
                                Text(path.steps.first { $0.bookID == item?.id }?.note ?? path.subtitle).font(.footnote).foregroundStyle(Palette.inkSoft)
                            }
                            .multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Palette.inkSoft)
                        }
                        .leaf()
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .padding(.horizontal, Space.margin)
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Details").font(.headline)
            VStack(spacing: 0) {
                NavigationLink(value: Route.subject(subject)) { DetailLine("Subject", subject.title, isLink: true) }.buttonStyle(.plain)
                if let year = item?.yearText { DetailLine("First published", year) }
                if let years = item?.authorYears { DetailLine("Author’s life", years) }
                if let topics = item?.topics, !topics.isEmpty { DetailLine("Topics", topics.prefix(4).joined(separator: ", ")) }
                if let book, book.pageCount > 0 {
                    DetailLine("Length", book.format == .pdf ? "\(book.pageCount) pages" : "About \(book.pageCount) pages")
                }
                if let book, let url = book.fileURL { DetailLine("On this device", "\(book.format.rawValue.uppercased()), \(size(url))") }
                DetailLine("Availability", availability)
                DetailLine("Source", source.name)
            }
            .leaf(padding: 0)
            Text(book?.rights ?? source.rights).font(.footnote).foregroundStyle(Palette.inkSoft)
            if let item, item.mayBeInCopyrightOutsideUS(currentYear: Calendar.current.component(.year, from: .now)) {
                Label("The author died within the last 70 years, so this work may still be in copyright where you live. Please check before downloading outside the United States.", systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(Palette.caution)
            }
            if let url = book?.pageURL ?? item?.editions.first?.pageURL {
                Link(destination: url) { Label("View at \(source.name)", systemImage: "arrow.up.right") }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
            }
        }
        .padding(.horizontal, Space.margin)
    }

    private var source: BookSourceID { book?.source ?? item?.editions.first?.source ?? .projectGutenberg }

    private var availability: String {
        if book?.isDownloaded == true { return "Ready to read offline" }
        if let item, !item.editions.isEmpty { return "Free download" }
        return "Not on this device"
    }

    private func size(_ url: URL) -> String {
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        return Int64(bytes).formatted(.byteCount(style: .file))
    }

    @ViewBuilder private var similar: some View {
        let others = Array(catalog.index.books(in: subject).filter { $0.id != item?.id }.prefix(10))
        if !others.isEmpty { Block("More in \(subject.title)") { CatalogShelf(items: others, width: 96) } }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button(book?.isFavourite == true ? "Remove from favourites" : "Add to favourites", systemImage: book?.isFavourite == true ? "heart.fill" : "heart") {
                if let target = book ?? item.map({ library.add($0) }) { library.toggleFavourite(target); Haptics.tap() }
            }
            .symbolEffect(.bounce, value: book?.isFavourite)
            Menu("More", systemImage: "ellipsis.circle") {
                Button("Add to a collection", systemImage: "square.stack") {
                    if book == nil, let item { library.add(item) }
                    shelving = true
                }
                if let url = item?.editions.first?.pageURL { ShareLink(item: url, subject: Text(title), message: Text("\(title) by \(author)")) }
                if let book {
                    Button("Edit details", systemImage: "pencil") { editing = true }
                    if book.isDownloaded, book.source != .imported {
                        Button("Remove download", systemImage: "arrow.down.circle.dotted") { library.removeDownload(book) }
                    }
                    Button("Remove from library", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                }
            }
        }
    }
}

private struct DetailLine: View {
    let name: String, value: String
    var isLink = false
    init(_ name: String, _ value: String, isLink: Bool = false) { self.name = name; self.value = value; self.isLink = isLink }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).foregroundStyle(Palette.inkSoft)
            Spacer(minLength: Space.m)
            Text(value).multilineTextAlignment(.trailing).foregroundStyle(isLink ? Palette.accent : Palette.ink)
        }
        .font(.subheadline)
        .padding(.horizontal, Space.m)
        .frame(minHeight: 46)
        .contentShape(.rect)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.rule.opacity(0.6)).frame(height: 0.5).padding(.leading, Space.m) }
        .accessibilityElement(children: .combine)
    }
}

/// The main button, which always names the next useful thing to do.
struct BookActions: View {
    let item: CatalogBook?
    let book: Book?
    var origin: CGRect?
    @Environment(LibraryService.self) private var library
    @Environment(DownloadService.self) private var downloads
    @Environment(Router.self) private var router
    @Query private var sessions: [ReadingSession]

    var body: some View {
        VStack(spacing: Space.m) {
            if let book, book.progress > 0, book.status == .reading {
                VStack(spacing: 6) {
                    ProgressLine(fraction: book.progress)
                    HStack {
                        Text(book.progress, format: .percent.precision(.fractionLength(0)))
                        Spacer()
                        if let left = book.minutesLeft(pagesPerMinute: ReadingStats(sessions.map(\.sample)).pagesPerMinute) { Text("\(Pace.describe(minutes: left)) left") }
                    }
                    .font(.caption).monospacedDigit().foregroundStyle(Palette.inkSoft)
                }
                .frame(maxWidth: 320)
            }
            HStack(spacing: Space.s) {
                primary
                statusMenu
            }
            .frame(maxWidth: 420)
            if case let .paused(reason) = state {
                Text(reason).font(.footnote).foregroundStyle(Palette.caution).multilineTextAlignment(.center)
            }
        }
    }

    private var state: DownloadState? { item.flatMap { downloads.states[$0.id] } }

    @ViewBuilder private var primary: some View {
        if let book, book.isDownloaded {
            Button(book.status == .finished ? "Read again" : book.progress > 0 ? "Continue reading" : "Start reading") { router.read(book, from: origin) }
                .buttonStyle(FilledButtonStyle(expands: true))
                .accessibilityIdentifier("read")
        } else if let item {
            switch state {
            case nil: Button("Download") { downloads.start(item) }.buttonStyle(FilledButtonStyle(expands: true)).accessibilityIdentifier("download")
            case .paused: Button("Try again") { downloads.start(item) }.buttonStyle(FilledButtonStyle(expands: true))
            case .waiting: DownloadProgress(fraction: nil, label: "Waiting") { downloads.cancel(item.id) }
            case let .running(fraction): DownloadProgress(fraction: fraction, label: "Downloading") { downloads.cancel(item.id) }
            case .preparing: DownloadProgress(fraction: nil, label: "Opening the box", cancel: nil)
            }
        } else {
            Text("This file isn’t on this device. Import it again to keep reading.").font(.subheadline).foregroundStyle(Palette.inkSoft).frame(maxWidth: .infinity)
        }
    }

    private var statusMenu: some View {
        Menu {
            Picker("Reading status", selection: Binding { book?.status ?? .none } set: { new in
                if let target = book ?? item.map({ library.add($0) }) { library.setStatus(new, for: target) }
            }) {
                ForEach(ReadingStatus.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
        } label: {
            Image(systemName: book?.status == .wantToRead ? "bookmark.fill" : book?.status == .finished ? "checkmark" : "bookmark")
                .font(.body.weight(.semibold))
                .frame(width: 50, height: 50)
                .foregroundStyle(Palette.accent)
                .background(Palette.accent.opacity(0.12), in: .circle)
                .contentTransition(.symbolEffect(.replace))
        }
        .accessibilityLabel("Reading status")
        .accessibilityValue(book?.status.title ?? ReadingStatus.none.title)
        .accessibilityIdentifier("status")
    }
}

private struct DownloadProgress: View {
    let fraction: Double?
    let label: String
    let cancel: (() -> Void)?

    var body: some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: 6) {
                Text(fraction.map { "\(label), \($0.formatted(.percent.precision(.fractionLength(0))))" } ?? "\(label)…").font(.subheadline.weight(.medium)).monospacedDigit()
                if let fraction { ProgressLine(fraction: fraction) } else { ProgressView().progressViewStyle(.linear).tint(Palette.accent) }
            }
            if let cancel { Button("Cancel", systemImage: "xmark", action: cancel).labelStyle(.iconOnly).frame(width: 44, height: 44) }
        }
        .padding(.leading, Space.l)
        .padding(.trailing, cancel == nil ? Space.l : Space.xs)
        .frame(minHeight: 50)
        .frame(maxWidth: .infinity)
        .background(Palette.accent.opacity(0.12), in: .capsule)
    }
}

/// What the reader has drawn out of this book.
private struct BookNotes: View {
    @Bindable var book: Book
    @Environment(LibraryService.self) private var library
    @Environment(Router.self) private var router
    @State private var opened: Annotation?
    @State private var newTakeaway = ""
    @State private var newAction = ""
    @State private var reflecting = false
    @State private var showsAll = false

    private var marks: [Annotation] { (book.annotations ?? []).filter { $0.kind != .bookmark }.sorted { $0.progress < $1.progress } }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text("Your margins").font(.literary(.title2, .semibold)).accessibilityAddTraits(.isHeader)
            passages
            takeaways
            actions
            journal
        }
        .padding(.horizontal, Space.margin)
        .sheet(item: $opened) { MarkSheet(mark: $0) }
        .sheet(isPresented: $reflecting) { ReflectionSheet(book: book) }
    }

    @ViewBuilder private var passages: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Passages").font(.headline)
            if marks.isEmpty {
                Text("Highlights, quotations and notes you make while reading will gather here.").font(.subheadline).foregroundStyle(Palette.inkSoft)
            }
            ForEach(showsAll ? marks : Array(marks.prefix(3))) { mark in
                Button { opened = mark } label: { MarkRow(mark: mark, showsSource: false) }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if book.isDownloaded { Button("Open in the book", systemImage: "book") { router.read(book, at: mark.locator) } }
                        Button("Delete", systemImage: "trash", role: .destructive) { library.delete(mark) }
                    }
            }
            if marks.count > 3 { Button(showsAll ? "Show fewer" : "Show all \(marks.count)") { withAnimation(Motion.settle) { showsAll.toggle() } }.font(.subheadline.weight(.medium)).frame(minHeight: 44) }
        }
    }

    private var takeaways: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Key takeaways").font(.headline)
            ForEach((book.takeaways ?? []).sorted { $0.createdAt < $1.createdAt }) { item in
                Text(item.text).font(.literary(.body)).marginRule()
                    .contextMenu { Button("Delete", systemImage: "trash", role: .destructive) { library.delete(item) } }
            }
            AddLine(prompt: "An idea worth keeping", text: $newTakeaway) { library.addTakeaway($0, to: book) }
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Put into practice").font(.headline)
            ForEach((book.actions ?? []).sorted { $0.createdAt < $1.createdAt }) { ActionRow(action: $0) }
            AddLine(prompt: "One small thing to do differently", text: $newAction) { library.addAction($0, book: book) }
        }
    }

    private var journal: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Reflections").font(.headline)
            ForEach((book.journal ?? []).sorted { $0.createdAt > $1.createdAt }) { entry in
                NavigationLink(value: Route.journal(entry.id)) { JournalRow(entry: entry, showsBook: false) }.buttonStyle(PressableStyle())
            }
            Button("Write a reflection", systemImage: "square.and.pencil") { reflecting = true }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
        }
    }
}

struct AddLine: View {
    let prompt: String
    @Binding var text: String
    let add: (String) -> Void

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        HStack {
            TextField(prompt, text: $text, axis: .vertical).submitLabel(.done)
            Button("Add", systemImage: "plus.circle.fill", action: commit).labelStyle(.iconOnly).font(.title2).frame(width: 44, height: 44).disabled(trimmed.isEmpty)
        }
        .padding(.leading, Space.m)
        .padding(.vertical, 4)
        .background(Palette.raised, in: .rect(cornerRadius: 14))
    }

    private func commit() {
        let words = trimmed
        guard !words.isEmpty else { return }
        withAnimation(Motion.settle) { add(words) }
        text = ""
        Haptics.success()
    }
}

struct EditBookSheet: View {
    @Bindable var book: Book
    @Environment(LibraryService.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var author = ""
    @State private var subject = Subject.literature

    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $title, axis: .vertical)
                TextField("Author", text: $author)
                Picker("Subject", selection: $subject) { ForEach(Subject.allCases) { Text($0.title).tag($0) } }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Edit details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        book.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        book.author = author.trimmingCharacters(in: .whitespacesAndNewlines)
                        book.subject = subject
                        library.save()
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .paper()
        }
        .presentationDetents([.medium, .large])
        .onAppear { title = book.title; author = book.author; subject = book.subject }
    }
}

/// Files one book on any number of the reader's collections.
struct ShelvesSheet: View {
    let book: Book
    @Query(sort: \Shelf.name) private var shelves: [Shelf]
    @Environment(LibraryService.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(shelves) { shelf in
                    let isOn = (shelf.books ?? []).contains { $0.id == book.id }
                    Button { library.toggle(book, on: shelf); Haptics.tap() } label: {
                        HStack {
                            Text(shelf.name).foregroundStyle(Palette.ink)
                            Spacer()
                            if isOn { Image(systemName: "checkmark").foregroundStyle(Palette.accent) }
                        }
                        .frame(minHeight: 32)
                    }
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
                AddLine(prompt: "New collection", text: $name) { new in
                    let shelf = Shelf(name: new)
                    library.context.insert(shelf)
                    library.toggle(book, on: shelf)
                }
                .listRowInsets(EdgeInsets())
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Collections")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .paper()
        }
        .presentationDetents([.medium, .large])
    }
}
