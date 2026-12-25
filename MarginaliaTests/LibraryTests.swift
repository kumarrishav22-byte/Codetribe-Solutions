import PDFKit
import SwiftData
import XCTest
@testable import Marginalia

@MainActor
final class LibraryTests: XCTestCase {
    private var persistence: Persistence!
    private var library: LibraryService!
    private var preferences: Preferences!

    override func setUp() async throws {
        persistence = Persistence.open(inMemory: true)
        library = LibraryService(context: persistence.container.mainContext)
        preferences = Preferences()
    }

    override func tearDown() async throws {
        for book in try persistence.container.mainContext.fetch(FetchDescriptor<Book>()) { library.delete(book) }
        library = nil
        persistence = nil
    }

    private func temporary(_ name: String) -> URL { FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)-\(name)") }
    private func handbook() throws -> URL { try XCTUnwrap(Bundle.main.url(forResource: Handbook.resource, withExtension: "epub")) }

    // MARK: Importing

    func testImportsAnEPUBWithItsDetails() async throws {
        let book = try await BookImporter(library: library).importFile(at: try handbook())
        XCTAssertEqual(book.title, "The Reader’s Handbook")
        XCTAssertEqual(book.author, "Marginalia")
        XCTAssertEqual(book.format, .epub)
        XCTAssertEqual(book.source, .imported)
        XCTAssertGreaterThan(book.wordCount, 1000)
        XCTAssertTrue(book.isDownloaded)
    }

    func testImportsAPDFWithItsPageCount() async throws {
        let url = temporary("Two pages.pdf")
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 400)
        try UIGraphicsPDFRenderer(bounds: bounds).writePDF(to: url) { context in
            for text in ["One", "Two"] { context.beginPage(); text.draw(at: CGPoint(x: 40, y: 40), withAttributes: nil) }
        }
        let book = try await BookImporter(library: library).importFile(at: url)
        XCTAssertEqual(book.format, .pdf)
        XCTAssertEqual(book.pageCount, 2)
        XCTAssertNotNil(book.coverData)
    }

    func testRefusesAFileThatOnlyLooksLikeABook() async throws {
        let url = temporary("Fake.epub")
        try Data("not a book".utf8).write(to: url)
        do {
            _ = try await BookImporter(library: library).importFile(at: url)
            XCTFail("A text file was accepted as an EPUB")
        } catch { XCTAssertTrue(error is ImportError) }
        XCTAssertEqual(try persistence.container.mainContext.fetchCount(FetchDescriptor<Book>()), 0)
    }

    // MARK: Keeping

    func testDeletingABookRemovesItsFile() async throws {
        let book = try await BookImporter(library: library).importFile(at: try handbook())
        let file = try XCTUnwrap(book.fileURL)
        library.delete(book)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testAddingACatalogueBookTwiceKeepsOneCopy() throws {
        let item = try XCTUnwrap(CatalogService().index.books.first)
        XCTAssertEqual(library.add(item).id, library.add(item).id)
        XCTAssertEqual(try persistence.container.mainContext.fetchCount(FetchDescriptor<Book>()), 1)
    }

    func testBackupRoundTrip() async throws {
        let book = try await BookImporter(library: library).importFile(at: try handbook())
        book.progress = 0.4
        library.annotate(.highlight, text: "A line worth keeping", in: book, progress: 0.3)
        library.addTakeaway("One idea", to: book)
        library.addAction("Try it", book: book)
        library.context.insert(JournalEntry(title: "Monday", body: "Read by the window.", book: book))
        library.save()
        let data = try BackupService(library: library, preferences: preferences).make(includeFiles: true)

        let other = Persistence.open(inMemory: true)
        let restored = LibraryService(context: other.container.mainContext)
        let service = BackupService(library: restored, preferences: preferences)
        XCTAssertEqual(try service.restore(data), 5)
        let copy = try XCTUnwrap(try other.container.mainContext.fetch(FetchDescriptor<Book>()).first)
        XCTAssertEqual(copy.progress, 0.4)
        XCTAssertEqual(copy.annotations?.first?.text, "A line worth keeping")
        XCTAssertEqual(copy.takeaways?.count, 1)
        XCTAssertEqual(copy.actions?.count, 1)
        XCTAssertEqual(copy.journal?.first?.body, "Read by the window.")
        XCTAssertTrue(copy.isDownloaded)
        // Restoring again must not duplicate anything.
        XCTAssertEqual(try service.restore(data), 0)
    }

    func testRestoreRefusesOtherFiles() {
        XCTAssertThrowsError(try BackupService(library: library, preferences: preferences).restore(Data("hello".utf8)))
    }
}
