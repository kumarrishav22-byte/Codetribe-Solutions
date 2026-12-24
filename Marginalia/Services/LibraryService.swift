import Foundation
import Observation
import SwiftData

/// All changes to the reader's own data go through here.
@MainActor @Observable
final class LibraryService {
    @ObservationIgnored let context: ModelContext

    init(context: ModelContext) { self.context = context }

    func save() { try? context.save() }

    func book(catalogID: String) -> Book? {
        var query = FetchDescriptor<Book>(predicate: #Predicate { $0.catalogID == catalogID }, sortBy: [SortDescriptor(\.addedAt)])
        query.fetchLimit = 1
        return try? context.fetch(query).first
    }

    func book(id: UUID) -> Book? {
        var query = FetchDescriptor<Book>(predicate: #Predicate { $0.id == id })
        query.fetchLimit = 1
        return try? context.fetch(query).first
    }

    /// The library copy of a catalogue title, created on first use.
    @discardableResult
    func add(_ item: CatalogBook) -> Book {
        if let existing = book(catalogID: item.id) { return existing }
        let book = Book(title: item.title, author: item.author)
        book.catalogID = item.id
        book.summary = item.summary
        book.publication = item.yearText.map { "First published \($0)" } ?? ""
        book.subject = item.subject
        let edition = item.editions.first
        book.source = edition?.source ?? .projectGutenberg
        book.rights = book.source.rights
        book.pageURL = edition?.pageURL
        book.artworkURL = item.artworkURL
        context.insert(book)
        save()
        return book
    }

    func setStatus(_ status: ReadingStatus, for book: Book) {
        book.status = status
        switch status {
        case .reading: book.startedAt = book.startedAt ?? .now; book.finishedAt = nil
        case .finished: book.startedAt = book.startedAt ?? .now; book.finishedAt = .now
        case .wantToRead, .none: book.finishedAt = nil
        }
        save()
    }

    func toggleFavourite(_ book: Book) { book.isFavourite.toggle(); save() }

    func toggle(_ book: Book, on shelf: Shelf) {
        var books = shelf.books ?? []
        if let i = books.firstIndex(where: { $0.id == book.id }) { books.remove(at: i) } else { books.append(book) }
        shelf.books = books
        save()
    }

    /// Frees the space but keeps progress, notes and history.
    func removeDownload(_ book: Book) {
        if let url = book.fileURL { try? FileManager.default.removeItem(at: url) }
        book.fileName = nil
        save()
    }

    func delete(_ book: Book) {
        if let url = book.fileURL { try? FileManager.default.removeItem(at: url) }
        context.delete(book)
        save()
    }

    @discardableResult
    func annotate(_ kind: AnnotationKind, text: String, in book: Book?, locator: String? = nil, chapter: String? = nil, progress: Double = 0, colour: HighlightColour = .straw, attribution: String = "") -> Annotation {
        let mark = Annotation(kind: kind, text: text, book: book)
        mark.locator = locator
        mark.chapter = chapter
        mark.progress = progress
        mark.colour = colour
        mark.attribution = attribution
        context.insert(mark)
        save()
        return mark
    }

    func delete(_ item: any PersistentModel) { context.delete(item); save() }

    func addTakeaway(_ text: String, to book: Book) { context.insert(Takeaway(text: text, book: book)); save() }

    func addAction(_ text: String, origin: String = "", book: Book?) { context.insert(ActionPoint(text: text, origin: origin, book: book)); save() }

    func review(_ mark: Annotation, _ response: ReviewSchedule.Response) {
        let next = ReviewSchedule.next(after: response, stage: mark.reviewStage, now: .now)
        mark.reviewStage = next.stage
        mark.reviewDue = next.due
        mark.lastReviewedAt = .now
        save()
    }

    // MARK: Export

    func exportedBooks(only book: Book? = nil) -> [ExportedBook] {
        let books = book.map { [$0] } ?? ((try? context.fetch(FetchDescriptor<Book>(sortBy: [SortDescriptor(\.title)]))) ?? [])
        var out = books.map { book in
            ExportedBook(
                title: book.title, author: book.author, subject: book.subject.title,
                passages: (book.annotations ?? []).filter { !$0.text.isEmpty || !$0.note.isEmpty }.sorted { $0.progress < $1.progress }.map(Self.passage),
                takeaways: (book.takeaways ?? []).sorted { $0.createdAt < $1.createdAt }.map(\.text),
                actions: (book.actions ?? []).sorted { $0.createdAt < $1.createdAt }.map { .init(text: $0.text, done: $0.completedAt != nil) },
                reflections: (book.journal ?? []).sorted { $0.createdAt < $1.createdAt }.map(Self.reflection)
            )
        }
        if book == nil {
            // Things worth keeping that belong to no book.
            let loose = ExportedBook(
                title: "Unshelved", author: "Various", subject: "General",
                passages: ((try? context.fetch(FetchDescriptor<Annotation>())) ?? []).filter { $0.book == nil }.map(Self.passage),
                actions: ((try? context.fetch(FetchDescriptor<ActionPoint>())) ?? []).filter { $0.book == nil }.map { .init(text: $0.text, done: $0.completedAt != nil) },
                reflections: ((try? context.fetch(FetchDescriptor<JournalEntry>())) ?? []).filter { $0.book == nil }.map(Self.reflection)
            )
            out.append(loose)
        }
        return out.filter { !$0.isEmpty }
    }

    private static func passage(_ a: Annotation) -> ExportedBook.Passage {
        .init(kind: a.kind.title, text: a.book == nil && !a.attribution.isEmpty ? "\(a.text)\n\(a.attribution)" : a.text, note: a.note, chapter: a.chapter, created: a.createdAt)
    }

    private static func reflection(_ j: JournalEntry) -> ExportedBook.Reflection { .init(title: j.title, body: j.body, created: j.createdAt) }
}
