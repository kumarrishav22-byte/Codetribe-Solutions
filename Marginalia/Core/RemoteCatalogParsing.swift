import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// A page of search results from a remote public-domain catalogue.
struct RemotePage: Codable, Sendable {
    var books: [CatalogBook]
    var next: URL?
    var total: Int?
}

/// Reads the JSON served by Gutendex, an open-source index of Project Gutenberg.
enum GutendexParser {
    private struct Response: Decodable {
        struct Person: Decodable {
            var name: String
            var birth_year: Int?
            var death_year: Int?
        }

        struct Item: Decodable {
            var id: Int
            var title: String
            var authors: [Person]
            var translators: [Person]?
            var subjects: [String]?
            var bookshelves: [String]?
            var summaries: [String]?
            var languages: [String]?
            var copyright: Bool?
            var media_type: String?
            var formats: [String: String]
            var download_count: Int?
        }

        var count: Int?
        var next: String?
        var results: [Item]
    }

    static func parse(_ data: Data) throws -> RemotePage {
        let response = try JSONDecoder().decode(Response.self, from: data)
        let books = response.results.compactMap { item -> CatalogBook? in
            // Only texts that are explicitly free of copyright and exist as an EPUB.
            guard item.copyright == false,
                  item.media_type.map({ $0 == "Text" }) ?? true,
                  item.formats.keys.contains(where: { $0.hasPrefix("application/epub+zip") })
            else { return nil }
            let headings = (item.subjects ?? []) + (item.bookshelves ?? [])
            return CatalogBook(
                id: "pg-\(item.id)",
                title: cleanTitle(item.title),
                author: item.authors.first.map { displayName($0.name) } ?? "Unknown author",
                authorBirth: item.authors.first?.birth_year,
                authorDeath: item.authors.first?.death_year,
                translator: item.translators?.first.map { displayName($0.name) },
                year: nil,
                subject: Subject.infer(from: headings),
                topics: Array(headings.map(shortHeading).uniqued().prefix(6)),
                summary: cleanSummary(item.summaries?.first ?? ""),
                why: nil,
                gutenberg: item.id,
                standardEbooks: nil,
                language: item.languages?.first ?? "en",
                downloadCount: item.download_count
            )
        }
        return RemotePage(books: books, next: response.next.flatMap(URL.init(string:)), total: response.count)
    }

    /// "Aurelius, Marcus, Emperor of Rome" becomes "Marcus Aurelius".
    static func displayName(_ catalogued: String) -> String {
        let withoutNotes = catalogued.replacingOccurrences(of: #"\s*\([^)]*\)"#, with: "", options: .regularExpression)
        let parts = withoutNotes.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count > 1 else { return withoutNotes.trimmingCharacters(in: .whitespaces) }
        // A second part with a digit is a date, not a forename.
        if parts[1].contains(where: \.isNumber) { return parts[0] }
        // "Thomas, à Kempis" and "Francis, of Assisi" already read forwards; "Emperor of Rome" is an office.
        if parts[1].first?.isLowercase == true { return "\(parts[0]) \(parts[1])" }
        if parts[1].contains(" of ") { return parts[0] }
        return "\(parts[1]) \(parts[0])"
    }

    static func cleanTitle(_ title: String) -> String {
        title.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: ": ")
            .replacingOccurrences(of: " : ", with: ": ")
    }

    private static func cleanSummary(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s*\(This is an automatically generated summary\.\)"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\" \n"))
    }

    private static func shortHeading(_ heading: String) -> String {
        let head = heading.replacingOccurrences(of: "Browsing: ", with: "")
            .replacingOccurrences(of: "Category: ", with: "")
        return head.components(separatedBy: " -- ").first ?? head
    }
}

/// Reads Project Gutenberg's own OPDS search feed: the fallback when Gutendex is unreachable.
final class GutenbergOPDSParser: NSObject, XMLParserDelegate {
    private var books: [CatalogBook] = []
    private var next: URL?
    private var inEntry = false
    private var text = ""
    private var entryID = "", entryTitle = "", entryContent = ""
    private let base: URL

    private init(base: URL) { self.base = base }

    static func parse(_ data: Data, base: URL) throws -> RemotePage {
        let delegate = GutenbergOPDSParser(base: base)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else { throw parser.parserError ?? CocoaError(.fileReadCorruptFile) }
        return RemotePage(books: delegate.books, next: delegate.next, total: nil)
    }

    func parser(_: XMLParser, didStartElement name: String, namespaceURI _: String?, qualifiedName _: String?, attributes: [String: String]) {
        text = ""
        if name == "entry" {
            inEntry = true
            entryID = ""; entryTitle = ""; entryContent = ""
        } else if name == "link", !inEntry, attributes["rel"] == "next", let href = attributes["href"] {
            next = URL(string: href, relativeTo: base)?.absoluteURL
        }
    }

    func parser(_: XMLParser, foundCharacters string: String) { text += string }

    func parser(_: XMLParser, didEndElement name: String, namespaceURI _: String?, qualifiedName _: String?) {
        guard inEntry else { return }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch name {
        case "id": entryID = value
        case "title": entryTitle = value
        case "content": entryContent = value
        case "entry":
            inEntry = false
            // Entries for authors and subjects sit in the same feed; only books match this shape.
            guard let match = entryID.range(of: #"ebooks/\d+"#, options: .regularExpression),
                  let number = Int(entryID[match].dropFirst("ebooks/".count))
            else { return }
            books.append(CatalogBook(
                id: "pg-\(number)",
                title: GutendexParser.cleanTitle(entryTitle),
                author: entryContent.isEmpty ? "Unknown author" : GutendexParser.displayName(entryContent),
                subject: Subject.infer(from: [entryTitle]),
                topics: [], summary: "", gutenberg: number, language: "en"
            ))
        default: break
        }
    }
}

extension Sequence where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
