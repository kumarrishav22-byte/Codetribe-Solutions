import SwiftData
import SwiftUI

/// A catalogue cover that opens its detail page.
struct CatalogCover: View {
    let item: CatalogBook
    var width: CGFloat = 112
    var showsTitle = true

    var body: some View {
        NavigationLink(value: Route.catalog(item)) {
            CoverCaption(info: item.cover, width: width, title: showsTitle ? item.title : nil, detail: item.author)
        }
        .buttonStyle(PressableStyle())
        .coverSource(item.id)
        .accessibilityIdentifier("cover-\(item.id)")
    }
}

/// A cover from the reader's own library, with progress underneath.
struct LibraryCover: View {
    let book: Book
    var width: CGFloat = 112

    var body: some View {
        NavigationLink(value: Route.book(book.id)) {
            VStack(alignment: .leading, spacing: 0) {
                CoverCaption(info: book.cover, width: width, title: book.title, detail: detail)
                if book.status == .reading, book.progress > 0 { ProgressLine(fraction: book.progress).frame(width: width).padding(.top, 6) }
            }
        }
        .buttonStyle(PressableStyle())
        .coverSource(book.id.uuidString)
        .contextMenu { BookMenu(book: book) }
        .accessibilityIdentifier("book-\(book.title)")
    }

    private var detail: String {
        if book.status == .finished { return "Finished" }
        return book.author.isEmpty ? book.format.rawValue.uppercased() : book.author
    }
}

private struct CoverCaption: View {
    let info: CoverInfo
    let width: CGFloat
    let title: String?
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            CoverView(info: info, width: width).padding(.bottom, Space.s)
            if let title {
                Text(title).font(.literary(.subheadline, .semibold)).foregroundStyle(Palette.ink).lineLimit(2).multilineTextAlignment(.leading)
                Text(detail).font(.caption).foregroundStyle(Palette.inkSoft).lineLimit(1)
            }
        }
        .frame(width: width, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(info.title), \(detail)")
        .accessibilityAddTraits(.isButton)
    }
}

/// A shelf of catalogue books that tilt as they pass.
struct CatalogShelf: View {
    let items: [CatalogBook]
    var width: CGFloat = 112

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: Space.m) {
                ForEach(items) { item in CatalogCover(item: item, width: width).shelfScroll() }
            }
            .padding(.horizontal, Space.margin)
            .padding(.bottom, Space.s)
        }
        .scrollIndicators(.hidden)
    }
}

struct LibraryShelf: View {
    let books: [Book]
    var width: CGFloat = 112

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: Space.m) {
                ForEach(books) { book in LibraryCover(book: book, width: width).shelfScroll() }
            }
            .padding(.horizontal, Space.margin)
            .padding(.bottom, Space.s)
        }
        .scrollIndicators(.hidden)
    }
}

/// A title in a list: cover, what it is, and whether the reader already has it.
struct CatalogRow: View {
    let item: CatalogBook
    var note: String?
    var status: ReadingStatus?

    var body: some View {
        NavigationLink(value: Route.catalog(item)) {
            HStack(alignment: .top, spacing: Space.m) {
                CoverView(info: item.cover, width: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.literary(.headline, .semibold)).foregroundStyle(Palette.ink).lineLimit(3)
                    Text(item.author).font(.subheadline).foregroundStyle(Palette.inkSoft).lineLimit(1)
                    if let text = note ?? (item.summary.isEmpty ? nil : item.summary) {
                        Text(text).font(.footnote).foregroundStyle(Palette.inkSoft).lineLimit(note == nil ? 2 : 6)
                    }
                    if let status, status != .none {
                        Label(status.title, systemImage: status.symbol).font(.caption.weight(.medium)).foregroundStyle(Palette.accent)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
        .coverSource(item.id)
        .accessibilityIdentifier("row-\(item.id)")
    }
}

struct LibraryRow: View {
    let book: Book

    var body: some View {
        NavigationLink(value: Route.book(book.id)) {
            HStack(spacing: Space.m) {
                CoverView(info: book.cover, width: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text(book.title).font(.literary(.headline, .semibold)).foregroundStyle(Palette.ink).lineLimit(2)
                    if !book.author.isEmpty { Text(book.author).font(.subheadline).foregroundStyle(Palette.inkSoft).lineLimit(1) }
                    HStack(spacing: Space.s) {
                        if book.progress > 0, book.status == .reading {
                            ProgressLine(fraction: book.progress).frame(maxWidth: 120)
                            Text(book.progress, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                        } else if book.status != .none { Text(book.status.title) }
                        if book.isDownloaded { Image(systemName: "arrow.down.circle.fill").accessibilityLabel("On this device") }
                        if book.isFavourite { Image(systemName: "heart.fill").accessibilityLabel("Favourite") }
                    }
                    .font(.caption)
                    .foregroundStyle(Palette.inkSoft)
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
        .coverSource(book.id.uuidString)
        .contextMenu { BookMenu(book: book) }
    }
}

/// Everything that can be done to a library book, wherever its cover appears.
struct BookMenu: View {
    let book: Book
    @Environment(LibraryService.self) private var library
    @Environment(Router.self) private var router
    @Query(sort: \Shelf.name) private var shelves: [Shelf]

    var body: some View {
        if book.isDownloaded { Button("Read", systemImage: "book") { router.read(book) } }
        Button(book.isFavourite ? "Remove from favourites" : "Add to favourites", systemImage: book.isFavourite ? "heart.slash" : "heart") { library.toggleFavourite(book) }
        Menu("Reading status", systemImage: "bookmark") { StatusPicker(book: book) }
        if !shelves.isEmpty {
            Menu("Collections", systemImage: "square.stack") {
                ForEach(shelves) { shelf in
                    let isOn = (shelf.books ?? []).contains { $0.id == book.id }
                    Button { library.toggle(book, on: shelf) } label: {
                        if isOn { Label(shelf.name, systemImage: "checkmark") } else { Text(shelf.name) }
                    }
                }
            }
        }
    }
}

struct StatusPicker: View {
    let book: Book
    @Environment(LibraryService.self) private var library

    var body: some View {
        Picker("Reading status", selection: Binding { book.status } set: { library.setStatus($0, for: book) }) {
            ForEach(ReadingStatus.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
        }
    }
}

/// A saved passage, ruled in the margin with the colour it was marked in.
struct MarkRow: View {
    let mark: Annotation
    var showsSource = true

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if mark.kind == .bookmark {
                Label(mark.text.isEmpty ? (mark.chapter ?? "Bookmark") : mark.text, systemImage: "bookmark.fill").font(.literary(.body)).lineLimit(2)
            } else {
                Text(mark.text).font(.literary(.body)).lineSpacing(3).lineLimit(8)
            }
            if !mark.note.isEmpty { Text(mark.note).font(.subheadline).foregroundStyle(Palette.ink) }
            Text(footer).font(.caption).foregroundStyle(Palette.inkSoft).lineLimit(1)
        }
        .foregroundStyle(Palette.ink)
        .multilineTextAlignment(.leading)
        .marginRule(mark.kind == .bookmark ? Palette.rule : Color(hex: mark.colour.hex), width: 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var footer: String {
        var parts: [String] = []
        if showsSource, !mark.sourceLine.isEmpty { parts.append(mark.sourceLine) }
        if let chapter = mark.chapter, !chapter.isEmpty, !(mark.kind == .bookmark && mark.text.isEmpty) { parts.append(chapter) }
        parts.append(mark.createdAt.formatted(date: .abbreviated, time: .omitted))
        return parts.joined(separator: " · ")
    }
}

/// A reading path as a run of spines with progress underneath.
struct PathCard: View {
    let path: ReadingPath
    let finished: Set<String>
    @Environment(CatalogService.self) private var catalog

    var body: some View {
        let books = catalog.index.books(of: path)
        let done = books.filter { finished.contains($0.id) }.count
        NavigationLink(value: Route.path(path.id)) {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(spacing: -34) {
                    ForEach(Array(books.prefix(4).enumerated()), id: \.element.id) { offset, item in
                        CoverView(info: item.cover, width: 66).zIndex(Double(4 - offset)).accessibilityHidden(true)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(path.title).font(.literary(.title3, .semibold)).foregroundStyle(Palette.ink).lineLimit(2)
                    Text(path.subtitle).font(.subheadline).foregroundStyle(Palette.inkSoft).lineLimit(2)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if done > 0 { ProgressLine(fraction: Double(done) / Double(max(books.count, 1))) }
                Text(done > 0 ? "\(done) of \(books.count) finished" : "\(books.count) books").font(.caption).foregroundStyle(Palette.inkSoft)
            }
            .leaf(padding: Space.m + 2)
        }
        .buttonStyle(PressableStyle())
    }
}

extension [Book] {
    /// Catalogue identifiers of the books the reader has finished.
    var finishedIDs: Set<String> { Set(filter { $0.status == .finished }.compactMap(\.catalogID)) }
    var statuses: [String: ReadingStatus] {
        Dictionary(compactMap { b in b.catalogID.map { ($0, b.status) } }, uniquingKeysWith: { a, _ in a })
    }
}

/// Lays covers out in as many columns as fit.
struct CoverGrid<Content: View>: View {
    var width: CGFloat = 104
    @ViewBuilder var content: Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: width, maximum: width + 24), spacing: Space.m, alignment: .top)], alignment: .leading, spacing: Space.l) { content }
            .padding(.horizontal, Space.margin)
    }
}
