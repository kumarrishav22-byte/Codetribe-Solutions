import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let marginaliaBackup = UTType(exportedAs: "app.marginalia.backup", conformingTo: .data)
}

/// Everything personal in one file. Plain value types keep the format independent of the database.
struct Backup: Codable {
    struct BookRecord: Codable {
        var id: UUID, catalogID: String?, title: String, author: String, summary: String, publication: String
        var subject: String, source: String, rights: String, pageURL: URL?, artworkURL: URL?, cover: Data?
        var format: String, wordCount: Int, pageCount: Int, status: String, isFavourite: Bool
        var addedAt: Date, lastOpenedAt: Date?, startedAt: Date?, finishedAt: Date?
        var progress: Double, locator: String?, chapter: String?
        var file: Data?
    }
    struct MarkRecord: Codable {
        var id: UUID, book: UUID?, kind: String, text: String, note: String, colour: String, chapter: String?, locator: String?
        var progress: Double, createdAt: Date, stage: Int, due: Date, reviewedAt: Date?, attribution: String
    }
    struct TextRecord: Codable { var id: UUID, book: UUID?, text: String, createdAt: Date }
    struct ActionRecord: Codable { var id: UUID, book: UUID?, text: String, origin: String, createdAt: Date, completedAt: Date?, outcome: String }
    struct JournalRecord: Codable { var id: UUID, book: UUID?, title: String, body: String, createdAt: Date, editedAt: Date }
    struct SessionRecord: Codable { var id: UUID, book: UUID?, startedAt: Date, seconds: Double, pages: Double, title: String, subject: String }
    struct ShelfRecord: Codable { var id: UUID, name: String, createdAt: Date, books: [UUID] }

    var version = 1
    var createdAt = Date.now
    var books: [BookRecord] = []
    var marks: [MarkRecord] = []
    var takeaways: [TextRecord] = []
    var actions: [ActionRecord] = []
    var journal: [JournalRecord] = []
    var sessions: [SessionRecord] = []
    var shelves: [ShelfRecord] = []
    var preferences: [String: Data] = [:]
}

enum BackupError: LocalizedError {
    case unreadable, tooNew
    var errorDescription: String? {
        self == .unreadable ? "This file isn’t a Marginalia backup, or it is damaged." : "This backup was made by a newer version of Marginalia. Update the app, then try again."
    }
}

@MainActor
struct BackupService {
    let library: LibraryService
    let preferences: Preferences

    private func all<T: PersistentModel>(_: T.Type) throws -> [T] { try library.context.fetch(FetchDescriptor<T>()) }

    /// - Parameter includeFiles: embeds imported books, which cannot be downloaded again.
    func make(includeFiles: Bool) throws -> Data {
        var backup = Backup()
        backup.books = try all(Book.self).map { b in
            Backup.BookRecord(id: b.id, catalogID: b.catalogID, title: b.title, author: b.author, summary: b.summary, publication: b.publication,
                              subject: b.subjectRaw, source: b.sourceRaw, rights: b.rights, pageURL: b.pageURL, artworkURL: b.artworkURL, cover: b.coverData,
                              format: b.formatRaw, wordCount: b.wordCount, pageCount: b.pageCount, status: b.statusRaw, isFavourite: b.isFavourite,
                              addedAt: b.addedAt, lastOpenedAt: b.lastOpenedAt, startedAt: b.startedAt, finishedAt: b.finishedAt,
                              progress: b.progress, locator: b.locator, chapter: b.chapter,
                              file: includeFiles && b.source == .imported ? b.fileURL.flatMap { try? Data(contentsOf: $0) } : nil)
        }
        backup.marks = try all(Annotation.self).map { .init(id: $0.id, book: $0.book?.id, kind: $0.kindRaw, text: $0.text, note: $0.note, colour: $0.colourRaw, chapter: $0.chapter, locator: $0.locator, progress: $0.progress, createdAt: $0.createdAt, stage: $0.reviewStage, due: $0.reviewDue, reviewedAt: $0.lastReviewedAt, attribution: $0.attribution) }
        backup.takeaways = try all(Takeaway.self).map { .init(id: $0.id, book: $0.book?.id, text: $0.text, createdAt: $0.createdAt) }
        backup.actions = try all(ActionPoint.self).map { .init(id: $0.id, book: $0.book?.id, text: $0.text, origin: $0.origin, createdAt: $0.createdAt, completedAt: $0.completedAt, outcome: $0.outcome) }
        backup.journal = try all(JournalEntry.self).map { .init(id: $0.id, book: $0.book?.id, title: $0.title, body: $0.body, createdAt: $0.createdAt, editedAt: $0.editedAt) }
        backup.sessions = try all(ReadingSession.self).map { .init(id: $0.id, book: $0.book?.id, startedAt: $0.startedAt, seconds: $0.seconds, pages: $0.pages, title: $0.bookTitle, subject: $0.subjectRaw) }
        backup.shelves = try all(Shelf.self).map { .init(id: $0.id, name: $0.name, createdAt: $0.createdAt, books: ($0.books ?? []).map(\.id)) }
        backup.preferences = preferences.snapshot()
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(backup)
    }

    /// Merges a backup into the library. Records already present are left as they are, so
    /// restoring twice, or onto a library in use, never duplicates or overwrites anything.
    /// - Returns: how many records were added.
    @discardableResult
    func restore(_ data: Data) throws -> Int {
        guard let backup = try? PropertyListDecoder().decode(Backup.self, from: data) else { throw BackupError.unreadable }
        guard backup.version <= 1 else { throw BackupError.tooNew }
        let context = library.context
        var added = 0
        let existing = try all(Book.self)
        var books = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let byCatalog = Dictionary(existing.compactMap { b in b.catalogID.map { ($0, b) } }, uniquingKeysWith: { a, _ in a })

        for r in backup.books where books[r.id] == nil {
            if let id = r.catalogID, let same = byCatalog[id] { books[r.id] = same; continue }
            let b = Book(title: r.title, author: r.author)
            b.id = r.id; b.catalogID = r.catalogID; b.summary = r.summary; b.publication = r.publication
            b.subjectRaw = r.subject; b.sourceRaw = r.source; b.rights = r.rights; b.pageURL = r.pageURL; b.artworkURL = r.artworkURL; b.coverData = r.cover
            b.formatRaw = r.format; b.wordCount = r.wordCount; b.pageCount = r.pageCount; b.statusRaw = r.status; b.isFavourite = r.isFavourite
            b.addedAt = r.addedAt; b.lastOpenedAt = r.lastOpenedAt; b.startedAt = r.startedAt; b.finishedAt = r.finishedAt
            b.progress = r.progress; b.locator = r.locator; b.chapter = r.chapter
            if let file = r.file {
                let name = "\(r.id.uuidString).\(b.format.rawValue)"
                try file.write(to: FileStore.books.appending(path: name), options: .atomic)
                b.fileName = name
            }
            context.insert(b)
            books[r.id] = b
            added += 1
        }
        func link(_ id: UUID?) -> Book? { id.flatMap { books[$0] } }

        let marks = Set(try all(Annotation.self).map(\.id))
        for r in backup.marks where !marks.contains(r.id) {
            let m = Annotation(kind: AnnotationKind(rawValue: r.kind) ?? .highlight, text: r.text, book: link(r.book))
            m.id = r.id; m.note = r.note; m.colourRaw = r.colour; m.chapter = r.chapter; m.locator = r.locator; m.progress = r.progress
            m.createdAt = r.createdAt; m.reviewStage = r.stage; m.reviewDue = r.due; m.lastReviewedAt = r.reviewedAt; m.attribution = r.attribution
            context.insert(m); added += 1
        }
        let takeaways = Set(try all(Takeaway.self).map(\.id))
        for r in backup.takeaways where !takeaways.contains(r.id) {
            let t = Takeaway(text: r.text, book: link(r.book)); t.id = r.id; t.createdAt = r.createdAt
            context.insert(t); added += 1
        }
        let actions = Set(try all(ActionPoint.self).map(\.id))
        for r in backup.actions where !actions.contains(r.id) {
            let a = ActionPoint(text: r.text, origin: r.origin, book: link(r.book)); a.id = r.id; a.createdAt = r.createdAt; a.completedAt = r.completedAt; a.outcome = r.outcome
            context.insert(a); added += 1
        }
        let journal = Set(try all(JournalEntry.self).map(\.id))
        for r in backup.journal where !journal.contains(r.id) {
            let j = JournalEntry(title: r.title, body: r.body, book: link(r.book)); j.id = r.id; j.createdAt = r.createdAt; j.editedAt = r.editedAt
            context.insert(j); added += 1
        }
        let sessions = Set(try all(ReadingSession.self).map(\.id))
        for r in backup.sessions where !sessions.contains(r.id) {
            let s = ReadingSession(book: link(r.book), startedAt: r.startedAt)
            s.id = r.id; s.seconds = r.seconds; s.pages = r.pages; s.bookTitle = r.title; s.subjectRaw = r.subject
            context.insert(s); added += 1
        }
        let shelves = Set(try all(Shelf.self).map(\.id))
        for r in backup.shelves where !shelves.contains(r.id) {
            let s = Shelf(name: r.name); s.id = r.id; s.createdAt = r.createdAt
            context.insert(s)
            s.books = r.books.compactMap { books[$0] }
            added += 1
        }
        preferences.restore(backup.preferences)
        try context.save()
        return added
    }
}

/// Hands generated data to the system's save dialogue.
struct ExportFile: FileDocument {
    static let readableContentTypes: [UTType] = [.marginaliaBackup, .json, .commaSeparatedText, .plainText]
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration _: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

extension NotesExport.Format {
    var type: UTType { switch self { case .markdown: UTType(filenameExtension: "md") ?? .plainText; case .csv: .commaSeparatedText; case .json: .json } }
}
