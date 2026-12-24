import Foundation
import Observation
import UIKit

struct OutlineItem: Identifiable, Hashable {
    let id: Int
    var title: String
    var level: Int
    /// Where in the whole book it starts, when known.
    var progress: Double?
}

struct SearchHit: Identifiable, Hashable {
    let id: Int
    var chapter: String?
    var before: String
    var match: String
    var after: String
    var locator: String
}

struct ReadingPosition: Equatable {
    var progress: Double = 0
    var chapter: String?
    /// Progress through the current chapter, where the format has chapters.
    var chapterProgress: Double?
    var pageLabel: String?
}

/// A passage the reader has selected.
struct Selection: Equatable {
    var text: String
    var locator: String
    var chapter: String?
    var progress: Double
}

enum SelectionAction { case highlight, note, quote }

/// A stored annotation, reduced to what an engine must draw.
struct PageMark: Hashable, Identifiable {
    var id: String
    var locator: String
    var hex: UInt32
    var hasNote: Bool
}

/// What the reader interface needs from a book format. EPUB and PDF each provide one, and the
/// interface never knows which it is talking to.
@MainActor @Observable
class ReadingEngine {
    enum Phase: Equatable { case loading, ready, failed(String) }

    var phase: Phase = .loading
    var position = ReadingPosition()
    var outline: [OutlineItem] = []
    /// Minutes left in the current chapter at a given pace. Nil until measured.
    func chapterMinutesLeft(pagesPerMinute _: Double) -> Double? { nil }

    @ObservationIgnored var onMove: ((ReadingPosition, _ locator: String, _ continuous: Bool) -> Void)?
    @ObservationIgnored var onTapPage: (() -> Void)?
    @ObservationIgnored var onTapMark: ((String) -> Void)?
    @ObservationIgnored var onSelect: ((SelectionAction, Selection) -> Void)?

    var viewController: UIViewController? { nil }
    func open(at _: String?, style _: ReadingStyle) async {}
    func close() {}
    func apply(_: ReadingStyle) {}
    func show(_: [PageMark]) {}
    func go(toLocator _: String) {}
    func go(to _: OutlineItem) {}
    func go(toProgress _: Double) {}
    func currentLocator() -> String? { nil }
    /// Delivers results as they are found, in reading order.
    func search(_: String, found _: @escaping ([SearchHit]) -> Void) async {}

    static func make(for book: Book, at url: URL) -> ReadingEngine {
        book.format == .pdf ? PDFEngine(url: url) : EPUBEngine(url: url)
    }
}
