import Foundation
import Observation

enum CatalogError: LocalizedError {
    case offline, unavailable, searchDisabled
    var errorDescription: String? {
        switch self {
        case .offline: "You appear to be offline. Everything already in your library still works."
        case .unavailable: "The public-domain catalogues aren’t answering at the moment. Please try again shortly."
        case .searchDisabled: "Online search is turned off in Settings, under Privacy."
        }
    }
}

/// A place that can be searched for free books. Add a conformance to add a source.
protocol RemoteCatalog: Sendable {
    func firstPage(query: String, subject: Subject?) -> URL?
    func owns(_ url: URL) -> Bool
    func parse(_ data: Data, from url: URL) throws -> RemotePage
}

/// Free JSON index of Project Gutenberg. Open source, so it can be self-hosted if it ever closes.
struct GutendexCatalog: RemoteCatalog {
    static let host = "gutendex.com"

    func firstPage(query: String, subject: Subject?) -> URL? {
        var parts = URLComponents(string: "https://\(Self.host)/books/")
        parts?.queryItems = [URLQueryItem(name: "languages", value: "en"), URLQueryItem(name: "copyright", value: "false"), URLQueryItem(name: "mime_type", value: "application/epub")]
        if !query.isEmpty { parts?.queryItems?.append(URLQueryItem(name: "search", value: query)) }
        if let subject { parts?.queryItems?.append(URLQueryItem(name: "topic", value: subject.gutenbergTopic)) }
        return parts?.url
    }

    func owns(_ url: URL) -> Bool { url.host() == Self.host }
    func parse(_ data: Data, from _: URL) throws -> RemotePage { try GutendexParser.parse(data) }
}

/// Project Gutenberg's own feed, meant for reading apps. Used when Gutendex does not answer.
struct GutenbergFeedCatalog: RemoteCatalog {
    func firstPage(query: String, subject: Subject?) -> URL? {
        var parts = URLComponents(string: "https://www.gutenberg.org/ebooks/search.opds/")
        let words = [query, query.isEmpty ? subject?.gutenbergTopic ?? "" : ""].filter { !$0.isEmpty }.joined(separator: " ")
        parts?.queryItems = [URLQueryItem(name: "query", value: words), URLQueryItem(name: "sort_order", value: "downloads")]
        return parts?.url
    }

    func owns(_ url: URL) -> Bool { url.host()?.hasSuffix("gutenberg.org") == true }
    func parse(_ data: Data, from url: URL) throws -> RemotePage { try GutenbergOPDSParser.parse(data, base: url) }
}

private extension Subject {
    var gutenbergTopic: String {
        switch self {
        case .growth: "conduct of life"
        case .finance: "economics"
        case .communication: "rhetoric"
        case .wisdom: "buddhism"
        case .strategy: "military"
        case .literature: "fiction"
        default: rawValue
        }
    }
}

/// The catalogue: a curated list shipped with the app, plus live search with an on-disk cache.
@MainActor @Observable
final class CatalogService {
    let index: CatalogIndex
    /// Titles met through search or browsing, newest first.
    private(set) var discovered: [CatalogBook] = []

    @ObservationIgnored private let sources: [any RemoteCatalog] = [GutendexCatalog(), GutenbergFeedCatalog()]
    @ObservationIgnored private let session: URLSession
    @ObservationIgnored private let discoveredFile = FileStore.catalogCache.appending(path: "discovered.json")
    private static let freshness: TimeInterval = 7 * 24 * 3600

    init(bundle: Bundle = .main) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.waitsForConnectivity = false
        session = URLSession(configuration: configuration)
        guard let url = bundle.url(forResource: "catalog", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let document = try? JSONDecoder().decode(CatalogDocument.self, from: data)
        else { fatalError("catalog.json is missing from the app or malformed. CatalogTests should have caught this.") }
        index = CatalogIndex(document)
        if let data = try? Data(contentsOf: discoveredFile) { discovered = (try? JSONDecoder().decode([CatalogBook].self, from: data)) ?? [] }
    }

    func book(_ id: String) -> CatalogBook? { index.book(id) ?? discovered.first { $0.id == id } }

    func search(_ query: String, subject: Subject? = nil) async throws -> RemotePage {
        var failure: Error = CatalogError.unavailable
        for source in sources {
            guard let url = source.firstPage(query: query, subject: subject) else { continue }
            do { return try await load(url, from: source) } catch {
                if Task.isCancelled { throw CancellationError() }
                failure = error
            }
        }
        throw friendly(failure)
    }

    func more(_ url: URL) async throws -> RemotePage {
        guard let source = sources.first(where: { $0.owns(url) }) else { throw CatalogError.unavailable }
        do { return try await load(url, from: source) } catch { throw friendly(error) }
    }

    private func friendly(_ error: Error) -> Error {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return CancellationError() }
        if let code = (error as? URLError)?.code, [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed].contains(code) { return CatalogError.offline }
        return CatalogError.unavailable
    }

    private func load(_ url: URL, from source: any RemoteCatalog) async throws -> RemotePage {
        let name = String(StampedFigure.seed(url.absoluteString), radix: 16) + ".json"
        let file = FileStore.catalogCache.appending(path: name)
        let cached = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(RemotePage.self, from: $0) }
        let age = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { -$0.timeIntervalSinceNow } ?? .infinity
        if let cached, age < Self.freshness { return cached }
        do {
            let (data, response) = try await session.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw CatalogError.unavailable }
            // Curated entries carry better descriptions than the remote record.
            var page = try source.parse(data, from: url)
            page.books = page.books.map { index.book($0.id) ?? $0 }
            try? JSONEncoder().encode(page).write(to: file, options: .atomic)
            return page
        } catch {
            if let cached { return cached } // Stale results beat none.
            throw error
        }
    }

    /// Remembers a title the reader actually opened, so it can be found again.
    func remember(_ book: CatalogBook) {
        guard index.book(book.id) == nil else { return }
        discovered.removeAll { $0.id == book.id }
        discovered.insert(book, at: 0)
        discovered = Array(discovered.prefix(40))
        try? JSONEncoder().encode(discovered).write(to: discoveredFile, options: .atomic)
    }

    func clearCache() {
        FileStore.empty(FileStore.catalogCache)
        discovered = []
    }
}
