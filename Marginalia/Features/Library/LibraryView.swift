import SwiftData
import SwiftUI
import UniformTypeIdentifiers

enum LibraryFilter: String, CaseIterable, Identifiable {
    case all = "All", reading = "Reading", want = "Want to read", finished = "Finished", favourites = "Favourites", downloaded = "Downloaded", imported = "Imported"
    var id: String { rawValue }

    func includes(_ book: Book) -> Bool {
        switch self {
        case .all: true
        case .reading: book.status == .reading
        case .want: book.status == .wantToRead
        case .finished: book.status == .finished
        case .favourites: book.isFavourite
        case .downloaded: book.isDownloaded
        case .imported: book.source == .imported
        }
    }

    var emptyMessage: String {
        switch self {
        case .all: "Add a free book from Discover, or import an EPUB or PDF you own."
        case .reading: "A book moves here when you open it."
        case .want: "Use the ribbon button on any book to save it for later."
        case .finished: "Books you complete will stand here."
        case .favourites: "Tap the heart on a book you’d recommend."
        case .downloaded: "Downloaded books open without a connection."
        case .imported: "Bring in DRM-free EPUB and PDF files from the Files app."
        }
    }
}

enum LibraryOrder: String, CaseIterable, Identifiable {
    case recent = "Recently opened", added = "Recently added", title = "Title", author = "Author", progress = "Progress"
    var id: String { rawValue }

    func sort(_ books: [Book]) -> [Book] {
        switch self {
        case .recent: books.sorted { ($0.lastOpenedAt ?? .distantPast, $0.addedAt) > ($1.lastOpenedAt ?? .distantPast, $1.addedAt) }
        case .added: books.sorted { $0.addedAt > $1.addedAt }
        case .title: books.sorted { $0.title.localizedCompare($1.title) == .orderedAscending }
        case .author: books.sorted { $0.author.localizedCompare($1.author) == .orderedAscending }
        case .progress: books.sorted { $0.progress > $1.progress }
        }
    }
}

struct LibraryView: View {
    @Query private var books: [Book]
    @Query(sort: \Shelf.name) private var shelves: [Shelf]
    @Environment(LibraryService.self) private var library
    @Environment(BookImporter.self) private var importer
    @Environment(Router.self) private var router
    @AppStorage("libraryOrder") private var order = LibraryOrder.recent
    @AppStorage("libraryAsList") private var asList = false
    @State private var filter = LibraryFilter.all
    @State private var importing = false
    @State private var namingShelf = false
    @State private var shelfName = ""

    private var shown: [Book] { order.sort(books.filter(filter.includes)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                ChipRow(options: LibraryFilter.allCases.map { ($0, $0.rawValue) }, selection: $filter)
                if filter == .all { collections }
                if shown.isEmpty { empty } else if asList {
                    LazyVStack(alignment: .leading, spacing: Space.l) { ForEach(shown) { LibraryRow(book: $0) } }.padding(.horizontal, Space.margin)
                } else {
                    CoverGrid { ForEach(shown) { LibraryCover(book: $0, width: 104) } }
                }
            }
            .padding(.vertical, Space.m)
            .animation(Motion.settle, value: filter)
            .animation(Motion.settle, value: order)
        }
        .navigationTitle("Library")
        .toolbar { toolbar }
        .overlay { if importer.isWorking { ProgressView("Checking the book…").padding(Space.l).background(.regularMaterial, in: .rect(cornerRadius: 16)) } }
        .paper()
        .fileImporter(isPresented: $importing, allowedContentTypes: [.epub, .pdf], allowsMultipleSelection: true) { result in
            Task { await add(result) }
        }
        .alert("New collection", isPresented: $namingShelf) {
            TextField("Name", text: $shelfName)
            Button("Cancel", role: .cancel) { shelfName = "" }
            Button("Create") {
                let name = shelfName.trimmingCharacters(in: .whitespacesAndNewlines)
                shelfName = ""
                guard !name.isEmpty else { return }
                let shelf = Shelf(name: name)
                library.context.insert(shelf)
                library.save()
                router.push(.shelf(shelf.id))
            }
        }
    }

    @ViewBuilder private var empty: some View {
        if filter == .imported {
            EmptyNote(title: "Nothing here yet", message: filter.emptyMessage, action: ("Import a book", { importing = true }))
        } else {
            EmptyNote(title: "Nothing here yet", message: filter.emptyMessage, action: ("Browse Discover", { router.tab = .discover }))
        }
    }

    private var collections: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: Space.m) {
                ForEach(shelves) { shelf in
                    NavigationLink(value: Route.shelf(shelf.id)) { ShelfTile(shelf: shelf) }.buttonStyle(PressableStyle())
                }
                Button { namingShelf = true } label: {
                    VStack(alignment: .leading, spacing: Space.s) {
                        Image(systemName: "plus").font(.title2).frame(width: 132, height: 92).background { RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.rule, style: StrokeStyle(lineWidth: 1.5, dash: [5, 5])) }
                        Text("New collection").font(.subheadline.weight(.medium))
                    }
                }
                .buttonStyle(PressableStyle())
                .foregroundStyle(Palette.accent)
            }
            .padding(.horizontal, Space.margin)
        }
        .scrollIndicators(.hidden)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("Import books", systemImage: "plus") { importing = true }.accessibilityIdentifier("import")
            Menu("View options", systemImage: "line.3.horizontal.decrease") {
                Picker("Sort by", selection: $order) { ForEach(LibraryOrder.allCases) { Text($0.rawValue).tag($0) } }
                Picker("Layout", selection: $asList) {
                    Label("Covers", systemImage: "square.grid.2x2").tag(false)
                    Label("List", systemImage: "list.bullet").tag(true)
                }
            }
        }
    }

    private func add(_ result: Result<[URL], Error>) async {
        switch result {
        case let .failure(error): router.message = error.localizedDescription
        case let .success(urls):
            var problems: [String] = []
            for url in urls {
                do { try await importer.importFile(at: url) } catch { problems.append("\(url.lastPathComponent): \(error.localizedDescription)") }
            }
            if problems.count < urls.count { Haptics.success(); filter = .all }
            if !problems.isEmpty { router.message = problems.joined(separator: "\n\n") }
        }
    }
}

private struct ShelfTile: View {
    let shelf: Shelf

    var body: some View {
        let books = shelf.books ?? []
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: -26) {
                ForEach(Array(books.prefix(4))) { CoverView(info: $0.cover, width: 50).accessibilityHidden(true) }
            }
            .frame(width: 132, height: 92)
            .background(Palette.sunk, in: .rect(cornerRadius: 12))
            Text(shelf.name).font(.literary(.subheadline, .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
            Text("\(books.count) \(books.count == 1 ? "book" : "books")").font(.caption).foregroundStyle(Palette.inkSoft)
        }
        .frame(width: 132, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct ShelfView: View {
    let id: UUID
    @Query private var matches: [Shelf]
    @Environment(LibraryService.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var choosing = false
    @State private var renaming = false
    @State private var confirmsDelete = false
    @State private var name = ""

    init(id: UUID) {
        self.id = id
        _matches = Query(filter: #Predicate<Shelf> { $0.id == id })
    }

    var body: some View {
        if let shelf = matches.first {
            let books = (shelf.books ?? []).sorted { $0.title.localizedCompare($1.title) == .orderedAscending }
            ScrollView {
                if books.isEmpty {
                    EmptyNote(title: "An empty shelf", message: "Choose books from your library to stand together here.", action: ("Add books", { choosing = true }))
                } else {
                    CoverGrid { ForEach(books) { LibraryCover(book: $0, width: 104) } }.padding(.vertical, Space.m)
                }
            }
            .navigationTitle(shelf.name)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Add books", systemImage: "plus") { choosing = true }
                    Menu("More", systemImage: "ellipsis.circle") {
                        Button("Rename", systemImage: "pencil") { name = shelf.name; renaming = true }
                        Button("Delete collection", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                    }
                }
            }
            .paper()
            .sheet(isPresented: $choosing) { ShelfPicker(shelf: shelf) }
            .alert("Rename collection", isPresented: $renaming) {
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    let new = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !new.isEmpty { shelf.name = new; library.save() }
                }
            }
            .confirmationDialog("Delete “\(shelf.name)”?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Delete collection", role: .destructive) { dismiss(); library.delete(shelf) }
            } message: { Text("The books stay in your library.") }
        }
    }
}

private struct ShelfPicker: View {
    let shelf: Shelf
    @Query(sort: \Book.title) private var books: [Book]
    @Environment(LibraryService.self) private var library
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let chosen = Set((shelf.books ?? []).map(\.id))
        NavigationStack {
            List(books) { book in
                Button { library.toggle(book, on: shelf); Haptics.tap() } label: {
                    HStack(spacing: Space.m) {
                        CoverView(info: book.cover, width: 36)
                        VStack(alignment: .leading) {
                            Text(book.title).font(.literary(.body, .semibold)).foregroundStyle(Palette.ink)
                            Text(book.author).font(.caption).foregroundStyle(Palette.inkSoft)
                        }
                        Spacer()
                        Image(systemName: chosen.contains(book.id) ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(Palette.accent)
                    }
                }
                .listRowBackground(Color.clear)
                .accessibilityAddTraits(chosen.contains(book.id) ? .isSelected : [])
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .navigationTitle(shelf.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .paper()
        }
    }
}
