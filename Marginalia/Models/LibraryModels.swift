import Foundation
import SwiftData

// Every attribute has a default and every relationship is optional: CloudKit requires both,
// so the same schema works with or without iCloud.

enum ReadingStatus: String, Codable, CaseIterable, Identifiable {
    case none, wantToRead, reading, finished
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: "Not on a list"
        case .wantToRead: "Want to read"
        case .reading: "Reading"
        case .finished: "Finished"
        }
    }
    var symbol: String {
        switch self {
        case .none: "minus"
        case .wantToRead: "bookmark"
        case .reading: "book"
        case .finished: "checkmark.circle"
        }
    }
}

@Model
final class Book {
    var id: UUID = UUID()
    /// Links back to the catalogue, for example `pg-2680`. Nil for imported files.
    var catalogID: String?
    var title: String = ""
    var author: String = ""
    var summary: String = ""
    var publication: String = ""
    var subjectRaw: String = Subject.literature.rawValue
    var sourceRaw: String = BookSourceID.imported.rawValue
    var rights: String = ""
    var pageURL: URL?
    var artworkURL: URL?
    @Attribute(.externalStorage) var coverData: Data?

    var formatRaw: String = BookFormat.epub.rawValue
    /// Name inside the books folder. The file itself never syncs; its absence means "not on this device".
    var fileName: String?
    var wordCount: Int = 0
    var pageCount: Int = 0

    var statusRaw: String = ReadingStatus.none.rawValue
    var isFavourite: Bool = false
    var addedAt: Date = Date.now
    var lastOpenedAt: Date?
    var startedAt: Date?
    var finishedAt: Date?

    var progress: Double = 0
    /// Exact reading position, in the reading engine's own format.
    var locator: String?
    var chapter: String?

    @Relationship(deleteRule: .cascade, inverse: \Annotation.book) var annotations: [Annotation]? = []
    @Relationship(deleteRule: .cascade, inverse: \Takeaway.book) var takeaways: [Takeaway]? = []
    @Relationship(deleteRule: .nullify, inverse: \ActionPoint.book) var actions: [ActionPoint]? = []
    @Relationship(deleteRule: .nullify, inverse: \JournalEntry.book) var journal: [JournalEntry]? = []
    @Relationship(deleteRule: .nullify, inverse: \ReadingSession.book) var sessions: [ReadingSession]? = []
    @Relationship(deleteRule: .nullify, inverse: \Shelf.books) var shelves: [Shelf]? = []

    init(title: String, author: String) {
        self.title = title
        self.author = author
    }

    var subject: Subject {
        get { Subject(rawValue: subjectRaw) ?? .literature }
        set { subjectRaw = newValue.rawValue }
    }
    var source: BookSourceID {
        get { BookSourceID(rawValue: sourceRaw) ?? .imported }
        set { sourceRaw = newValue.rawValue }
    }
    var format: BookFormat {
        get { BookFormat(rawValue: formatRaw) ?? .epub }
        set { formatRaw = newValue.rawValue }
    }
    var status: ReadingStatus {
        get { ReadingStatus(rawValue: statusRaw) ?? .none }
        set { statusRaw = newValue.rawValue }
    }

    var isDownloaded: Bool { fileURL != nil }
    var fileURL: URL? {
        guard let fileName else { return nil }
        let url = FileStore.books.appending(path: fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    var cover: CoverInfo {
        CoverInfo(id: catalogID ?? id.uuidString, title: title, author: author, subject: subject, imageData: coverData, artworkURL: artworkURL)
    }

    /// Minutes left at the reader's own pace. Nil until the length is known.
    func minutesLeft(pagesPerMinute: Double) -> Double? {
        guard pageCount > 0 else { return nil }
        return Double(pageCount) * (1 - progress) / pagesPerMinute
    }
}

enum AnnotationKind: String, Codable, CaseIterable, Identifiable {
    case highlight, quote, bookmark
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum HighlightColour: String, Codable, CaseIterable, Identifiable {
    case straw, verdigris, rose, sky
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var hex: UInt32 {
        switch self {
        case .straw: 0xE8B93E
        case .verdigris: 0x4FA692
        case .rose: 0xDB7382
        case .sky: 0x5B9BD0
        }
    }
}

@Model
final class Annotation {
    var id: UUID = UUID()
    var kindRaw: String = AnnotationKind.highlight.rawValue
    var text: String = ""
    var note: String = ""
    var colourRaw: String = HighlightColour.straw.rawValue
    var chapter: String?
    var locator: String?
    /// Position in the book from 0 to 1, for ordering.
    var progress: Double = 0
    var createdAt: Date = Date.now
    var reviewStage: Int = 0
    var reviewDue: Date = Date.now
    var lastReviewedAt: Date?
    /// Attribution that survives when a quotation has no library book behind it.
    var attribution: String = ""
    var book: Book?

    init(kind: AnnotationKind, text: String, book: Book?) {
        kindRaw = kind.rawValue
        self.text = text
        self.book = book
        reviewDue = ReviewSchedule.initialDue(created: .now)
    }

    var kind: AnnotationKind {
        get { AnnotationKind(rawValue: kindRaw) ?? .highlight }
        set { kindRaw = newValue.rawValue }
    }
    var colour: HighlightColour {
        get { HighlightColour(rawValue: colourRaw) ?? .straw }
        set { colourRaw = newValue.rawValue }
    }
    var sourceLine: String {
        guard let book else { return attribution }
        return book.author.isEmpty ? book.title : "\(book.title), \(book.author)"
    }
}

@Model
final class Takeaway {
    var id: UUID = UUID()
    var text: String = ""
    var createdAt: Date = Date.now
    var book: Book?
    init(text: String, book: Book?) { self.text = text; self.book = book }
}

@Model
final class ActionPoint {
    var id: UUID = UUID()
    var text: String = ""
    var origin: String = ""
    var createdAt: Date = Date.now
    var completedAt: Date?
    /// What happened when the idea met real life.
    var outcome: String = ""
    var book: Book?
    init(text: String, origin: String = "", book: Book?) { self.text = text; self.origin = origin; self.book = book }
}

@Model
final class JournalEntry {
    var id: UUID = UUID()
    var title: String = ""
    var body: String = ""
    var createdAt: Date = Date.now
    var editedAt: Date = Date.now
    var book: Book?
    init(title: String = "", body: String = "", book: Book? = nil) { self.title = title; self.body = body; self.book = book }
}

@Model
final class ReadingSession {
    var id: UUID = UUID()
    var startedAt: Date = Date.now
    var seconds: Double = 0
    var pages: Double = 0
    /// Copied so that history outlives a deleted book.
    var bookTitle: String = ""
    var subjectRaw: String = Subject.literature.rawValue
    var book: Book?

    init(book: Book?, startedAt: Date) {
        self.book = book
        self.startedAt = startedAt
        if let book {
            bookTitle = book.title
            subjectRaw = book.subjectRaw
        }
    }

    var sample: SessionSample {
        SessionSample(start: startedAt, seconds: seconds, pages: pages, bookID: book?.id, bookTitle: bookTitle, subject: Subject(rawValue: subjectRaw) ?? .literature)
    }
}

/// A collection the reader made.
@Model
final class Shelf {
    var id: UUID = UUID()
    var name: String = ""
    var createdAt: Date = Date.now
    var books: [Book]? = []
    init(name: String) { self.name = name }
}
