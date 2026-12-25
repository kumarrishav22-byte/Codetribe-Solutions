import Foundation

struct AuthorEntry: Hashable, Identifiable, Sendable {
    var name: String
    var years: String?
    var books: [CatalogBook]
    var id: String { name }

    /// Files under the surname, ignoring epithets such as "the Younger".
    var sortKey: String {
        let words = name.split(separator: " ").map(String.init)
        if let i = words.firstIndex(of: "the"), i > 0 { return words[..<i].joined(separator: " ") }
        return words.last ?? name
    }
}

/// Pure lookups over the catalogue. Everything the interface asks of it is answered here.
struct CatalogIndex: Sendable {
    let books: [CatalogBook]
    let paths: [ReadingPath]
    let features: [CollectionFeature]
    let insights: [DailyInsight]
    let authors: [AuthorEntry]
    private let byID: [String: CatalogBook]

    init(_ document: CatalogDocument) {
        books = document.books
        paths = document.paths
        features = document.features
        insights = document.insights
        byID = Dictionary(document.books.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        authors = Dictionary(grouping: document.books, by: \.author)
            .map { AuthorEntry(name: $0.key, years: $0.value.first?.authorYears, books: $0.value) }
            .sorted { $0.sortKey.localizedCaseInsensitiveCompare($1.sortKey) == .orderedAscending }
    }

    func book(_ id: String) -> CatalogBook? { byID[id] }
    func books(in subject: Subject) -> [CatalogBook] { books.filter { $0.subject == subject } }
    func books(of path: ReadingPath) -> [CatalogBook] { path.steps.compactMap { byID[$0.bookID] } }
    func paths(containing bookID: String) -> [ReadingPath] {
        paths.filter { $0.steps.contains { $0.bookID == bookID } }
    }

    /// The same choice all day, a different one tomorrow, and no repeats until all have been shown.
    func bookOfTheDay(on date: Date, calendar: Calendar = .current, interests: Set<Subject> = []) -> CatalogBook? {
        let preferred = books.filter { interests.contains($0.subject) }
        return Self.daily(from: preferred.count >= 7 ? preferred : books, on: date, calendar: calendar)
    }

    func insight(on date: Date, calendar: Calendar = .current) -> DailyInsight? {
        Self.daily(from: insights, on: date, calendar: calendar)
    }

    static func daily<T>(from items: [T], on date: Date, calendar: Calendar) -> T? {
        guard !items.isEmpty else { return nil }
        let epoch = calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 0))
        let day = calendar.dateComponents([.day], from: epoch, to: calendar.startOfDay(for: date)).day ?? 0
        // Stepping by a number coprime with the count visits every item once per cycle.
        var step = 37
        while Self.gcd(step, items.count) != 1 { step += 2 }
        let index = ((day * step) % items.count + items.count) % items.count
        return items[index]
    }

    private static func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }

    /// Curated suggestions: declared interests, then subjects actually read, then variety.
    func recommendations(interests: Set<Subject>, readingHistory: [Subject], excluding owned: Set<String>, limit: Int = 12) -> [CatalogBook] {
        var weights: [Subject: Double] = [:]
        for s in interests { weights[s, default: 0] += 3 }
        for s in readingHistory { weights[s, default: 0] += 1.5 }
        let inPaths = Set(paths.flatMap { $0.steps.prefix(2).map(\.bookID) })
        var pool: [(book: CatalogBook, score: Double)] = []
        for (order, book) in books.enumerated() where !owned.contains(book.id) {
            // Catalogue order breaks ties; the opening books of a path get a small lift.
            var score = weights[book.subject] ?? 0
            if inPaths.contains(book.id) { score += 1 }
            pool.append((book, score - Double(order) * 0.001))
        }
        var picked: [CatalogBook] = []
        // Each pick lowers its own shelf's score so one subject cannot fill the row.
        while picked.count < limit, let best = pool.indices.max(by: { pool[$0].score < pool[$1].score }) {
            let choice = pool.remove(at: best)
            picked.append(choice.book)
            for i in pool.indices where pool[i].book.subject == choice.book.subject { pool[i].score -= 1 }
        }
        return picked
    }

    func search(_ query: String) -> [CatalogBook] {
        TextMatch.rank(books, query: query) { book in
            [(book.title, 10), (book.author, 8), (book.subject.title, 4), (book.topics.joined(separator: " "), 4), (book.summary, 1)]
        }
    }
}

/// Case-, accent- and order-insensitive matching with simple field weights.
enum TextMatch {
    static func normalise(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "\u{2019}", with: "'")
    }

    static func tokens(_ query: String) -> [String] {
        normalise(query).split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
    }

    /// Zero unless every token appears in at least one field.
    static func score(tokens: [String], fields: [(String, Double)]) -> Double {
        guard !tokens.isEmpty else { return 0 }
        let normalised = fields.map { (normalise($0.0), $0.1) }
        var total = 0.0
        for token in tokens {
            var best = 0.0
            for (text, weight) in normalised where !text.isEmpty {
                guard let range = text.range(of: token) else { continue }
                let startsWord = range.lowerBound == text.startIndex || !text[text.index(before: range.lowerBound)].isLetter
                best = max(best, weight * (startsWord ? 1 : 0.4) * (range.lowerBound == text.startIndex ? 1.5 : 1))
            }
            if best == 0 { return 0 }
            total += best
        }
        return total
    }

    static func rank<T>(_ items: [T], query: String, fields: (T) -> [(String, Double)]) -> [T] {
        let words = tokens(query)
        var hits: [(item: T, order: Int, score: Double)] = []
        for (order, item) in items.enumerated() {
            let value = score(tokens: words, fields: fields(item))
            if value > 0 { hits.append((item, order, value)) }
        }
        hits.sort { a, b in a.score == b.score ? a.order < b.order : a.score > b.score }
        return hits.map { $0.item }
    }
}
