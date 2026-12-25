import XCTest
#if canImport(MarginaliaCore)
@testable import MarginaliaCore
#else
@testable import Marginalia
#endif

private let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    c.locale = Locale(identifier: "en_US_POSIX")
    return c
}()

private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
    utc.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
}

private func book(_ id: String, _ subject: Subject, title: String = "T", author: String = "A") -> CatalogBook {
    CatalogBook(id: id, title: title, author: author, subject: subject, topics: [], summary: "", gutenberg: 1, language: "en")
}

private func catalogIndex(_ books: [CatalogBook], paths: [ReadingPath] = []) -> CatalogIndex {
    CatalogIndex(CatalogDocument(books: books, paths: paths, features: [], insights: []))
}

final class CatalogIndexTests: XCTestCase {
    func testDailyPickIsStableWithinADayAndVisitsEverythingOnce() {
        let items = Array(0 ..< 74) // shares a factor with the default step of 37
        XCTAssertEqual(CatalogIndex.daily(from: items, on: date(2026, 3, 1, 1), calendar: utc),
                       CatalogIndex.daily(from: items, on: date(2026, 3, 1, 23), calendar: utc))
        let seen = (0 ..< 74).compactMap { CatalogIndex.daily(from: items, on: date(2026, 1, 1).addingTimeInterval(Double($0) * 86400), calendar: utc) }
        XCTAssertEqual(Set(seen).count, 74)
        XCTAssertNotNil(CatalogIndex.daily(from: items, on: date(1990, 1, 1), calendar: utc), "dates before the epoch must not trap")
        XCTAssertNil(CatalogIndex.daily(from: [Int](), on: date(2026, 1, 1), calendar: utc))
    }

    func testRecommendationsFavourInterestsButKeepVariety() {
        let books = (0 ..< 10).map { book("p\($0)", .psychology) } + (0 ..< 3).map { book("s\($0)", .science) }
        let picks = catalogIndex(books).recommendations(interests: [.psychology], readingHistory: [], excluding: ["p0"], limit: 6)
        XCTAssertEqual(picks.first?.subject, .psychology)
        XCTAssertTrue(picks.contains { $0.subject == .science })
        XCTAssertFalse(picks.contains { $0.id == "p0" })
        XCTAssertEqual(Set(picks.map(\.id)).count, 6)
    }

    func testSearchIgnoresCaseAccentsAndWordOrder() {
        let i = catalogIndex([
            book("1", .philosophy, title: "Pensées", author: "Blaise Pascal"),
            book("2", .philosophy, title: "Meditations", author: "Marcus Aurelius"),
        ])
        XCTAssertEqual(i.search("pascal PENSEES").map(\.id), ["1"])
        XCTAssertEqual(i.search("aurel").map(\.id), ["2"])
        XCTAssertTrue(i.search("pascal meditations").isEmpty)
        XCTAssertTrue(i.search("   ").isEmpty)
    }

    func testTitleMatchesOutrankSummaryMatches() {
        var a = book("a", .growth, title: "Other"); a.summary = "about habit"
        let b = book("b", .growth, title: "Habit")
        XCTAssertEqual(catalogIndex([a, b]).search("habit").map(\.id), ["b", "a"])
    }

    func testEditionsPreferStandardEbooks() {
        var b = book("a", .growth)
        b.standardEbooks = "marcus-aurelius/meditations/george-long"
        XCTAssertEqual(b.editions.map(\.source), [.standardEbooks, .projectGutenberg])
        XCTAssertEqual(b.editions[0].downloadURLs[0].absoluteString,
                       "https://standardebooks.org/ebooks/marcus-aurelius/meditations/george-long/downloads/marcus-aurelius_meditations_george-long.epub?source=download")
    }

    func testCoTranslatorsAreHyphenatedInTheFileName() {
        XCTAssertEqual(Edition.standardEbooks("leo-tolstoy/war-and-peace/louise-maude_aylmer-maude").downloadURLs[0].absoluteString,
                       "https://standardebooks.org/ebooks/leo-tolstoy/war-and-peace/louise-maude_aylmer-maude/downloads/leo-tolstoy_war-and-peace_louise-maude-aylmer-maude.epub?source=download")
    }

    func testCopyrightCautionUsesDeathPlusSeventy() {
        var b = book("a", .philosophy)
        XCTAssertFalse(b.mayBeInCopyrightOutsideUS(currentYear: 2026))
        b.authorDeath = 1970
        XCTAssertTrue(b.mayBeInCopyrightOutsideUS(currentYear: 2026))
        b.authorDeath = 1950
        XCTAssertFalse(b.mayBeInCopyrightOutsideUS(currentYear: 2026))
    }
}

final class RemoteCatalogTests: XCTestCase {
    func testDisplayNames() {
        XCTAssertEqual(GutendexParser.displayName("Aurelius, Marcus, Emperor of Rome"), "Marcus Aurelius")
        XCTAssertEqual(GutendexParser.displayName("Wells, H. G. (Herbert George)"), "H. G. Wells")
        XCTAssertEqual(GutendexParser.displayName("Marcus Aurelius, Emperor of Rome, 121-180"), "Marcus Aurelius")
        XCTAssertEqual(GutendexParser.displayName("Thomas, à Kempis, 1380-1471"), "Thomas à Kempis")
        XCTAssertEqual(GutendexParser.displayName("Francis, of Assisi, Saint"), "Francis of Assisi")
        XCTAssertEqual(GutendexParser.displayName("Augustine, Saint, Bishop of Hippo"), "Saint Augustine")
        XCTAssertEqual(GutendexParser.displayName("Plato"), "Plato")
        XCTAssertEqual(GutendexParser.displayName("Laozi, 604 BC-"), "Laozi")
    }

    func testGutendexKeepsOnlyFreeEpubTexts() throws {
        let json = """
        {"count":3,"next":"https://gutendex.com/books/?page=2","previous":null,"results":[
        {"id":2680,"title":"Meditations","authors":[{"name":"Marcus Aurelius, Emperor of Rome","birth_year":121,"death_year":180}],"summaries":["\\"Meditations\\" is a work. (This is an automatically generated summary.)"],"translators":[],"subjects":["Ethics -- Early works to 1800","Stoics"],"bookshelves":[],"languages":["en"],"copyright":false,"media_type":"Text","formats":{"application/epub+zip":"https://www.gutenberg.org/ebooks/2680.epub3.images"},"download_count":10},
        {"id":2,"title":"Restricted","authors":[],"copyright":true,"media_type":"Text","formats":{"application/epub+zip":"x"}},
        {"id":3,"title":"Audio","authors":[],"copyright":false,"media_type":"Sound","formats":{"audio/mpeg":"x"}}]}
        """
        let page = try GutendexParser.parse(Data(json.utf8))
        XCTAssertEqual(page.books.map(\.id), ["pg-2680"])
        XCTAssertEqual(page.books[0].subject, .philosophy)
        XCTAssertFalse(page.books[0].summary.contains("automatically"))
        XCTAssertEqual(page.next?.absoluteString, "https://gutendex.com/books/?page=2")
    }

    func testOPDSFeedSkipsNonBooksAndFindsNextPage() throws {
        let xml = """
        <?xml version="1.0"?><feed xmlns="http://www.w3.org/2005/Atom">
        <link rel="next" href="/ebooks/search.opds/?query=plato&amp;start_index=26"/>
        <entry><id>https://www.gutenberg.org/ebooks/authors/search.opds/?query=plato</id><title>Authors</title></entry>
        <entry><id>https://www.gutenberg.org/ebooks/1497.opds</id><title>The Republic</title><content type="text">Plato</content></entry>
        </feed>
        """
        let page = try GutenbergOPDSParser.parse(Data(xml.utf8), base: URL(string: "https://www.gutenberg.org/ebooks/")!)
        XCTAssertEqual(page.books.map(\.id), ["pg-1497"])
        XCTAssertEqual(page.books.first?.author, "Plato")
        XCTAssertEqual(page.next?.absoluteString, "https://www.gutenberg.org/ebooks/search.opds/?query=plato&start_index=26")
    }
}

final class ReadingStatsTests: XCTestCase {
    private func sample(_ start: Date, minutes: Double, pages: Double = 0, _ subject: Subject = .science) -> SessionSample {
        SessionSample(start: start, seconds: minutes * 60, pages: pages, bookID: nil, bookTitle: "", subject: subject)
    }

    func testTotalsByDayAndMonthIncludeEmptyPeriods() {
        let stats = ReadingStats([
            sample(date(2026, 3, 1, 8), minutes: 10, pages: 5),
            sample(date(2026, 3, 1, 20), minutes: 20, pages: 7),
            sample(date(2026, 1, 15), minutes: 30, pages: 10),
        ], calendar: utc)
        XCTAssertEqual(stats.total(on: date(2026, 3, 1)).minutes, 30)
        let week = stats.days(7, endingOn: date(2026, 3, 2))
        XCTAssertEqual(week.map(\.minutes), [0, 0, 0, 0, 0, 30, 0])
        XCTAssertEqual(stats.months(3, endingOn: date(2026, 3, 9)).map(\.minutes), [30, 0, 30])
        XCTAssertEqual(stats.totalPages, 22)
        XCTAssertEqual(stats.daysRead(inLast: 30, endingOn: date(2026, 3, 9)), 1)
    }

    func testSubjectsAreOrderedByTime() {
        let stats = ReadingStats([sample(date(2026, 1, 1), minutes: 5, .science), sample(date(2026, 1, 1), minutes: 9, .finance)], calendar: utc)
        XCTAssertEqual(stats.subjects.map(\.subject), [.finance, .science])
    }

    func testPaceFallsBackThenMeasuresThenClamps() {
        XCTAssertEqual(ReadingStats([], calendar: utc).pagesPerMinute, Pace.defaultPagesPerMinute)
        XCTAssertEqual(ReadingStats([sample(date(2026, 1, 1), minutes: 30, pages: 30)], calendar: utc).pagesPerMinute, 1)
        XCTAssertEqual(ReadingStats([sample(date(2026, 1, 1), minutes: 30, pages: 900)], calendar: utc).pagesPerMinute, 3)
    }

    func testDurations() {
        XCTAssertEqual(Pace.describe(minutes: 0.2), "Less than a minute")
        XCTAssertEqual(Pace.describe(minutes: 60), "1 hr")
        XCTAssertEqual(Pace.describe(minutes: 95), "1 hr 35 min")
        XCTAssertEqual(Pace.pages(words: 276), 2)
    }

    func testWordCountSkipsMarkupAndKeepsInlineTagsTogether() {
        let html = "<html><head><title>No no</title><style>p {a: b}</style></head><body><header>Hi</header><p>One <em>tw</em>o\nthree</p><p>four—five don't</p></body></html>"
        XCTAssertEqual(WordCounter.count(html: html), 7)
    }
}

final class NotesTests: XCTestCase {
    func testReviewIntervalsWidenAndReset() {
        let now = date(2026, 5, 1, 21)
        let first = ReviewSchedule.next(after: .later, stage: 0, now: now, calendar: utc)
        XCTAssertEqual(first.stage, 1)
        XCTAssertEqual(first.due, date(2026, 5, 5, 0))
        XCTAssertEqual(ReviewSchedule.next(after: .soon, stage: 4, now: now, calendar: utc).due, date(2026, 5, 2, 0))
        XCTAssertEqual(ReviewSchedule.next(after: .later, stage: 99, now: now, calendar: utc).stage, ReviewSchedule.intervals.count - 1)
    }

    private var exported: ExportedBook {
        ExportedBook(title: "A \"Book\"", author: "X, Y", subject: "Philosophy",
                     passages: [.init(kind: "Highlight", text: "Line one\nLine two", note: "=SUM(A1)", chapter: "I", created: date(2026, 1, 2))],
                     takeaways: ["Begin"], actions: [.init(text: "Walk", done: true)])
    }

    func testMarkdownExport() {
        let md = NotesExport.markdown([exported], exportedOn: date(2026, 1, 3))
        XCTAssertTrue(md.contains("> Line one\n> Line two"))
        XCTAssertTrue(md.contains("- [x] Walk"))
        XCTAssertTrue(md.contains("- Begin"))
    }

    func testCSVEscapesQuotesAndNeutralisesFormulas() {
        let csv = NotesExport.csv([exported])
        XCTAssertTrue(csv.contains("\"A \"\"Book\"\"\",\"X, Y\",Philosophy,Highlight"))
        XCTAssertTrue(csv.contains(",'=SUM(A1),"))
    }

    func testFormatDetectionReadsBytesNotNames() {
        XCTAssertEqual(BookFormat.detect(header: Data([0x50, 0x4B, 0x03, 0x04, 0])), .epub)
        XCTAssertEqual(BookFormat.detect(header: Data("junk\n%PDF-1.7".utf8)), .pdf)
        XCTAssertNil(BookFormat.detect(header: Data("<!doctype html>".utf8)))
        XCTAssertEqual(FileNaming.safe("On War: Vol/1"), "On War Vol 1")
        XCTAssertEqual(FileNaming.safe("///"), "Marginalia")
    }
}

/// The catalogue that ships with the app.
final class BundledCatalogTests: XCTestCase {
    private func load() throws -> CatalogDocument {
        #if canImport(MarginaliaCore)
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Marginalia/Resources/catalog.json")
        #else
        let url = try XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "json"))
        #endif
        return try JSONDecoder().decode(CatalogDocument.self, from: Data(contentsOf: url))
    }

    func testEveryBookIsComplete() throws {
        let document = try load()
        let topics = Set(Subject.allCases.flatMap(\.topics))
        XCTAssertGreaterThan(document.books.count, 100)
        XCTAssertEqual(Set(document.books.map(\.id)).count, document.books.count)
        for book in document.books {
            XCTAssertFalse(book.editions.isEmpty, book.title)
            XCTAssertFalse(book.summary.isEmpty, book.title)
            XCTAssertTrue(book.isCurated, book.title)
            XCTAssertFalse(book.topics.isEmpty, book.title)
            XCTAssertTrue(topics.isSuperset(of: book.topics), "\(book.title): \(book.topics)")
            XCTAssertTrue(book.editions.allSatisfy { $0.downloadURLs.allSatisfy { $0.scheme == "https" } }, book.title)
            if let birth = book.authorBirth, let death = book.authorDeath { XCTAssertLessThan(birth, death, book.title) }
        }
    }

    func testEveryShelfAndTopicHasBooks() throws {
        let document = try load()
        for subject in Subject.allCases {
            let shelf = document.books.filter { $0.subject == subject }
            XCTAssertGreaterThanOrEqual(shelf.count, 5, subject.title)
            for topic in subject.topics { XCTAssertTrue(shelf.contains { $0.topics.contains(topic) }, "\(subject.title) offers \(topic) but has no such book") }
        }
    }

    func testPathsCollectionsAndPassagesPointAtRealBooks() throws {
        let document = try load()
        let ids = Set(document.books.map(\.id))
        XCTAssertGreaterThanOrEqual(document.paths.count, 7)
        for path in document.paths {
            XCTAssertGreaterThanOrEqual(path.steps.count, 5, path.title)
            XCTAssertEqual(Set(path.steps.map(\.bookID)).count, path.steps.count, path.title)
            XCTAssertTrue(ids.isSuperset(of: path.steps.map(\.bookID)), path.title)
        }
        for feature in document.features { XCTAssertTrue(ids.isSuperset(of: feature.bookIDs), feature.title) }
        for insight in document.insights { XCTAssertTrue(ids.contains(insight.bookID), insight.text) }
    }
}
