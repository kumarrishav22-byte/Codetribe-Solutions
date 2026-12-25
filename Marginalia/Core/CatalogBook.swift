import Foundation

/// Where a book file legitimately comes from.
enum BookSourceID: String, Codable, Hashable, Sendable {
    case standardEbooks, projectGutenberg, imported, marginalia

    var name: String {
        switch self {
        case .standardEbooks: "Standard Ebooks"
        case .projectGutenberg: "Project Gutenberg"
        case .imported: "Imported by you"
        case .marginalia: "Marginalia"
        }
    }

    var homepage: URL? {
        switch self {
        case .standardEbooks: URL(string: "https://standardebooks.org")
        case .projectGutenberg: URL(string: "https://www.gutenberg.org")
        case .imported, .marginalia: nil
        }
    }

    var rights: String {
        switch self {
        case .standardEbooks:
            "The text is in the public domain in the United States. Standard Ebooks dedicates its own editorial work to the public domain under CC0 1.0."
        case .projectGutenberg:
            "In the public domain in the United States and distributed under the Project Gutenberg License, which is included in the book file."
        case .imported:
            "A personal copy that you supplied. It stays on this device."
        case .marginalia:
            "Written for this app and dedicated to the public domain under CC0 1.0."
        }
    }
}

/// One downloadable edition of a work. `downloadURLs` are tried in order.
struct Edition: Codable, Hashable, Identifiable, Sendable {
    var source: BookSourceID
    var pageURL: URL
    var downloadURLs: [URL]
    var id: String { pageURL.absoluteString }

    static func gutenberg(_ number: Int) -> Edition {
        let base = "https://www.gutenberg.org/ebooks/\(number)"
        return Edition(
            source: .projectGutenberg,
            pageURL: URL(string: base)!,
            downloadURLs: [".epub3.images", ".epub.images", ".epub.noimages"].map { URL(string: base + $0)! }
        )
    }

    /// - Parameter path: for example `marcus-aurelius/meditations/george-long`.
    static func standardEbooks(_ path: String) -> Edition {
        let page = "https://standardebooks.org/ebooks/\(path)"
        // Co-translators are joined with "_" in the page address but with "-" in the file name.
        let file = path.replacingOccurrences(of: "_", with: "-").replacingOccurrences(of: "/", with: "_")
        return Edition(
            source: .standardEbooks,
            pageURL: URL(string: page)!,
            downloadURLs: [URL(string: "\(page)/downloads/\(file).epub?source=download")!]
        )
    }
}

/// Catalogue metadata: what a book is and where it can be had. Never holds anything personal.
struct CatalogBook: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var title: String
    var author: String
    var authorBirth: Int?
    var authorDeath: Int?
    var translator: String?
    /// Year of first publication; negative for BCE.
    var year: Int?
    var subject: Subject
    var topics: [String]
    var summary: String
    /// Editorial note on what the book offers a reader today. Curated titles only.
    var why: String?
    var gutenberg: Int?
    var standardEbooks: String?
    var language: String
    var downloadCount: Int?

    var editions: [Edition] {
        [standardEbooks.map(Edition.standardEbooks), gutenberg.map(Edition.gutenberg)].compactMap { $0 }
    }

    /// Original artwork, for readers who prefer it to the app's own cloth covers.
    var artworkURL: URL? {
        gutenberg.flatMap { URL(string: "https://www.gutenberg.org/cache/epub/\($0)/pg\($0).cover.medium.jpg") }
    }

    var isCurated: Bool { why != nil }

    var authorYears: String? {
        switch (authorBirth, authorDeath) {
        case let (b?, d?): "\(Self.format(year: b))–\(Self.format(year: d))"
        case let (nil, d?): "died \(Self.format(year: d))"
        case let (b?, nil): "born \(Self.format(year: b))"
        default: nil
        }
    }

    var yearText: String? { year.map(Self.format(year:)) }

    static func format(year: Int) -> String { year < 0 ? "\(-year) BCE" : "\(year)" }

    /// Public-domain status here is judged by US law. Most other countries count from the
    /// author's death (60 years in India, 70 in the EU and UK), so flag recent authors.
    func mayBeInCopyrightOutsideUS(currentYear: Int) -> Bool {
        guard let authorDeath else { return false }
        return authorDeath + 70 >= currentYear
    }
}

extension CatalogBook {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        author = try c.decode(String.self, forKey: .author)
        authorBirth = try c.decodeIfPresent(Int.self, forKey: .authorBirth)
        authorDeath = try c.decodeIfPresent(Int.self, forKey: .authorDeath)
        translator = try c.decodeIfPresent(String.self, forKey: .translator)
        year = try c.decodeIfPresent(Int.self, forKey: .year)
        subject = try c.decode(Subject.self, forKey: .subject)
        topics = try c.decodeIfPresent([String].self, forKey: .topics) ?? []
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        why = try c.decodeIfPresent(String.self, forKey: .why)
        gutenberg = try c.decodeIfPresent(Int.self, forKey: .gutenberg)
        standardEbooks = try c.decodeIfPresent(String.self, forKey: .standardEbooks)
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? "en"
        downloadCount = try c.decodeIfPresent(Int.self, forKey: .downloadCount)
    }
}

/// An ordered course of reading.
struct ReadingPath: Codable, Hashable, Identifiable, Sendable {
    struct Step: Codable, Hashable, Identifiable, Sendable {
        var bookID: String
        var note: String
        var id: String { bookID }
    }

    var id: String
    var title: String
    var subtitle: String
    var intent: String
    var subject: Subject
    var steps: [Step]
}

/// A short passage quoted verbatim from a book in the catalogue.
struct DailyInsight: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var text: String
    var bookID: String
    var source: String
}

struct CollectionFeature: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var title: String
    var subtitle: String
    var subject: Subject
    var bookIDs: [String]
}

struct CatalogDocument: Codable, Sendable {
    var books: [CatalogBook]
    var paths: [ReadingPath]
    var features: [CollectionFeature]
    var insights: [DailyInsight]
}
