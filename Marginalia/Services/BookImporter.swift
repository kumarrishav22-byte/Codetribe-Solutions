import Foundation
import Observation
import PDFKit
import UIKit

enum ImportError: LocalizedError {
    case unsupported, protected, damaged, noSpace, noAccess
    var errorDescription: String? {
        switch self {
        case .unsupported: "This isn’t an EPUB or PDF file."
        case .protected: "This book is protected by DRM or a password. Marginalia opens only DRM-free books."
        case .damaged: "The file is damaged or incomplete and could not be opened."
        case .noSpace: "There isn’t enough free space on this device."
        case .noAccess: "Marginalia wasn’t allowed to read that file."
        }
    }
}

/// What can be learned from a book file by opening it once.
struct BookInspection {
    var title: String?
    var author: String?
    var summary: String?
    var subjects: [String] = []
    var cover: Data?
    var wordCount = 0
    var pageCount = 0
}

/// Checks, measures and files books, whether imported or downloaded.
@MainActor @Observable
final class BookImporter {
    @ObservationIgnored private let library: LibraryService
    private(set) var isWorking = false

    init(library: LibraryService) { self.library = library }

    /// Copies a file the reader picked. The original is never touched.
    @discardableResult
    func importFile(at url: URL) async throws -> Book {
        isWorking = true
        defer { isWorking = false }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let staged = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: staged) }
        do { try FileManager.default.copyItem(at: url, to: staged) } catch let error as CocoaError where error.code == .fileWriteOutOfSpace { throw ImportError.noSpace } catch { throw ImportError.noAccess }

        guard let format = BookFormat.detect(fileAt: staged) else { throw ImportError.unsupported }
        let inspection = try await Self.inspect(staged, as: format)
        let title = inspection.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let book = Book(title: title?.isEmpty == false ? title! : url.deletingPathExtension().lastPathComponent, author: inspection.author ?? "")
        book.source = .imported
        book.rights = BookSourceID.imported.rights
        book.summary = inspection.summary ?? ""
        book.subject = Subject.infer(from: inspection.subjects + [book.title])
        book.coverData = inspection.cover
        try file(staged, format: format, inspection: inspection, into: book)
        library.context.insert(book)
        library.save()
        return book
    }

    /// Puts a finished download in place.
    func adopt(_ staged: URL, for book: Book) async throws {
        guard let format = BookFormat.detect(fileAt: staged) else { throw ImportError.unsupported }
        let inspection = try await Self.inspect(staged, as: format)
        try file(staged, format: format, inspection: inspection, into: book)
        library.save()
    }

    private func file(_ staged: URL, format: BookFormat, inspection: BookInspection, into book: Book) throws {
        let name = "\(book.id.uuidString).\(format.rawValue)"
        let destination = FileStore.books.appending(path: name)
        do {
            if FileManager.default.fileExists(atPath: destination.path) { _ = try FileManager.default.replaceItemAt(destination, withItemAt: staged) } else { try FileManager.default.moveItem(at: staged, to: destination) }
        } catch { throw ImportError.noSpace }
        // Books that can be downloaded again don't belong in the device's backup; your own files do.
        if book.source != .imported, book.source != .marginalia {
            var file = destination, values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? file.setResourceValues(values)
        }
        book.fileName = name
        book.format = format
        book.wordCount = inspection.wordCount
        book.pageCount = inspection.pageCount
    }

    private static func inspect(_ url: URL, as format: BookFormat) async throws -> BookInspection {
        switch format {
        case .epub: return try await EPUBInspector.inspect(url)
        case .pdf: return try await Task.detached(priority: .userInitiated) { try inspectPDF(url) }.value
        }
    }

    private nonisolated static func inspectPDF(_ url: URL) throws -> BookInspection {
        guard let document = PDFDocument(url: url) else { throw ImportError.damaged }
        guard !document.isLocked else { throw ImportError.protected }
        guard document.pageCount > 0 else { throw ImportError.damaged }
        let info = document.documentAttributes ?? [:]
        var result = BookInspection()
        result.title = info[PDFDocumentAttribute.titleAttribute] as? String
        result.author = info[PDFDocumentAttribute.authorAttribute] as? String
        result.summary = info[PDFDocumentAttribute.subjectAttribute] as? String
        result.subjects = info[PDFDocumentAttribute.keywordsAttribute] as? [String] ?? []
        result.cover = document.page(at: 0)?.thumbnail(of: CGSize(width: 600, height: 900), for: .cropBox).jpegData(compressionQuality: 0.8)
        result.pageCount = document.pageCount
        return result
    }

    /// Places the bundled handbook in a new library so there is something to open offline.
    func installHandbook() async {
        // Once only: a reader who deletes it does not want it back.
        // One that arrived from another device through iCloud still needs its file.
        let existing = library.book(catalogID: Handbook.id)
        guard existing.map({ !$0.isDownloaded }) ?? !UserDefaults.standard.bool(forKey: Handbook.installedKey),
              let source = Bundle.main.url(forResource: Handbook.resource, withExtension: "epub") else { return }
        let staged = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        guard (try? FileManager.default.copyItem(at: source, to: staged)) != nil else { return }
        let book = existing ?? Book(title: Handbook.title, author: "Marginalia")
        book.catalogID = Handbook.id
        book.source = .marginalia
        book.rights = BookSourceID.marginalia.rights
        book.subject = .growth
        book.summary = Handbook.summary
        if existing == nil { library.context.insert(book) }
        do {
            try await adopt(staged, for: book)
            UserDefaults.standard.set(true, forKey: Handbook.installedKey)
        } catch { if existing == nil { library.delete(book) } }
    }
}

enum Handbook {
    static let id = "marginalia-handbook"
    static let installedKey = "handbookInstalled"
    static let resource = "handbook"
    static let title = "The Reader’s Handbook"
    static let summary = "A short guide to reading with a pencil in hand: choosing a book, marking it, remembering it and putting it to use. It also shows you around the app."
}
