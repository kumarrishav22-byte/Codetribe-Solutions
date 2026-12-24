import Foundation
import PDFKit
import UIKit

/// Draws a page, then tints it. The file itself is never altered.
private final class ThemedPage: PDFPage {
    nonisolated(unsafe) static var theme = ReadingTheme.paper

    override func draw(with box: PDFDisplayBox, to context: CGContext) {
        super.draw(with: box, to: context)
        let bounds = bounds(for: box)
        context.saveGState()
        switch Self.theme {
        case .paper: break
        case .sepia:
            context.setBlendMode(.multiply)
            context.setFillColor(UIColor(hex: Self.theme.page).cgColor)
            context.fill(bounds)
        case .dusk, .night:
            context.setBlendMode(.difference)
            context.setFillColor(UIColor.white.cgColor)
            context.fill(bounds)
            if Self.theme == .dusk {
                context.setBlendMode(.screen)
                context.setFillColor(UIColor(hex: Self.theme.page).cgColor)
                context.fill(bounds)
            }
        }
        context.restoreGState()
    }
}

private struct PDFLocator: Codable {
    var page: Int
    /// Top of the visible area in page coordinates.
    var x: Double?
    var y: Double?
    /// One rectangle per highlighted line.
    var lines: [CGRect]?

    var json: String { (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "{}" }
    init(page: Int, x: Double? = nil, y: Double? = nil, lines: [CGRect]? = nil) { self.page = page; self.x = x; self.y = y; self.lines = lines }
    init?(_ json: String) {
        guard let value = try? JSONDecoder().decode(Self.self, from: Data(json.utf8)) else { return nil }
        self = value
    }
}

private final class ReaderPDFView: PDFView {
    var onAction: ((SelectionAction) -> Void)?

    override func buildMenu(with builder: any UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard currentSelection?.string?.isEmpty == false else { return }
        let menu = UIMenu(title: "", options: .displayInline, children: [
            UIAction(title: "Highlight") { [weak self] _ in self?.onAction?(.highlight) },
            UIAction(title: "Note") { [weak self] _ in self?.onAction?(.note) },
            UIAction(title: "Save quote") { [weak self] _ in self?.onAction?(.quote) },
        ])
        builder.insertChild(menu, atStartOfMenu: .standardEdit)
    }
}

@MainActor
final class PDFEngine: ReadingEngine {
    private let url: URL
    private var document: PDFDocument?
    private let view = ReaderPDFView()
    private let host = UIViewController()
    private var delegateBox: PageClassProvider?
    private var destinations: [PDFDestination?] = []
    private var chapters: [(page: Int, title: String)] = []
    private var drawn: [PDFAnnotation] = []
    private var marks: [PageMark] = []
    private var style = ReadingStyle()
    private var isReady = false
    private var jumping = true
    private var observers: [NSObjectProtocol] = []
    private var scrollWatcher: Timer?
    private var lastReported: String?

    init(url: URL) { self.url = url }

    override var viewController: UIViewController? { host }

    private final class PageClassProvider: NSObject, PDFDocumentDelegate {
        func classForPage() -> AnyClass { ThemedPage.self }
    }

    override func open(at saved: String?, style: ReadingStyle) async {
        self.style = style
        ThemedPage.theme = style.theme
        let provider = PageClassProvider()
        delegateBox = provider
        guard let document = PDFDocument(url: url), document.pageCount > 0 else { phase = .failed(ImportError.damaged.localizedDescription); return }
        guard !document.isLocked else { phase = .failed(ImportError.protected.localizedDescription); return }
        document.delegate = provider
        self.document = document

        view.frame = host.view.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.addSubview(view)
        view.onAction = { [weak self] in self?.select($0) }
        view.document = document
        configure()
        tapDelegate.onTap = { [weak self] in self?.tapped($0) }
        let tap = UITapGestureRecognizer(target: tapDelegate, action: #selector(TapDelegate.fire))
        tap.delegate = tapDelegate
        view.addGestureRecognizer(tap)
        loadOutline(document)
        phase = .ready
        draw()

        observers.append(NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: view, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.report() }
        })
        // PDFView announces page changes but not scrolling within a page.
        scrollWatcher = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.report() } }
        // Positions can only be honoured once the view has a size.
        try? await Task.sleep(for: .milliseconds(80))
        fit()
        if let saved { go(toLocator: saved) }
        try? await Task.sleep(for: .milliseconds(120))
        isReady = true
        report()
    }

    override func close() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        scrollWatcher?.invalidate()
        view.document = nil
    }

    private final class TapDelegate: NSObject, UIGestureRecognizerDelegate {
        var onTap: ((UITapGestureRecognizer) -> Void)?
        @objc func fire(_ gesture: UITapGestureRecognizer) { onTap?(gesture) }
        func gestureRecognizer(_: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer) -> Bool { true }
    }
    private let tapDelegate = TapDelegate()

    private func tapped(_ gesture: UITapGestureRecognizer) {
        if view.currentSelection != nil { view.clearSelection(); return }
        let point = gesture.location(in: view)
        if let page = view.page(for: point, nearest: false), let hit = page.annotation(at: view.convert(point, to: page)) {
            if let id = hit.userName, drawn.contains(hit) { onTapMark?(id); return }
            if hit.type == "Link" { jumping = true; return } // PDFView follows links itself.
        }
        guard style.flow == .pages else { onTapPage?(); return }
        let edge = view.bounds.width * 0.22
        if point.x < edge, view.canGoToPreviousPage { view.goToPreviousPage(nil) } else if point.x > view.bounds.width - edge, view.canGoToNextPage { view.goToNextPage(nil) } else { onTapPage?() }
    }

    // MARK: Appearance

    private func configure() {
        let paged = style.flow == .pages
        view.displayDirection = paged ? .horizontal : .vertical
        view.displayMode = paged ? .singlePage : .singlePageContinuous
        view.usePageViewController(paged, withViewOptions: nil)
        view.displaysPageBreaks = !paged
        view.pageShadowsEnabled = false
        view.backgroundColor = UIColor(hex: style.theme.page)
        host.view.backgroundColor = UIColor(hex: style.theme.page)
    }

    private func fit() {
        view.autoScales = true
        view.minScaleFactor = view.scaleFactorForSizeToFit * 0.9
        view.maxScaleFactor = max(view.scaleFactorForSizeToFit * 5, 1)
    }

    override func apply(_ new: ReadingStyle) {
        let place = currentLocator()
        let rebuild = new.theme != style.theme || new.flow != style.flow
        style = new
        guard rebuild, let document else { return }
        jumping = true
        ThemedPage.theme = new.theme
        // Pages cache their rendering, so the document is handed over afresh.
        view.document = nil
        configure()
        view.document = document
        fit()
        if let place { go(toLocator: place) }
    }

    // MARK: Position

    private func locator() -> PDFLocator? {
        guard let document, let page = view.currentPage else { return nil }
        let index = document.index(for: page)
        guard style.flow == .scroll, let destination = view.currentDestination, destination.page == page else { return PDFLocator(page: index) }
        return PDFLocator(page: index, x: destination.point.x, y: destination.point.y)
    }

    override func currentLocator() -> String? { locator()?.json }

    private func progress(_ page: Int) -> Double {
        guard let count = document?.pageCount, count > 1 else { return 1 }
        return Double(page) / Double(count - 1)
    }

    private func chapter(at page: Int) -> String? { chapters.last { $0.page <= page }?.title }

    private func report() {
        guard isReady, let document, let place = locator() else { return }
        let json = place.json
        guard json != lastReported else { return }
        lastReported = json
        var next = ReadingPosition()
        next.progress = progress(place.page)
        next.chapter = chapter(at: place.page)
        next.pageLabel = "\(place.page + 1) of \(document.pageCount)"
        let continuous = !jumping
        jumping = false
        position = next
        onMove?(next, json, continuous)
    }

    override func go(toLocator json: String) {
        guard let place = PDFLocator(json), let page = document?.page(at: place.page) else { return }
        jumping = true
        if let line = place.lines?.first {
            view.go(to: line.insetBy(dx: 0, dy: -80), on: page)
        } else if let x = place.x, let y = place.y {
            view.go(to: PDFDestination(page: page, at: CGPoint(x: x, y: y)))
        } else {
            view.go(to: page)
        }
    }

    override func go(to item: OutlineItem) {
        guard destinations.indices.contains(item.id), let destination = destinations[item.id] else { return }
        jumping = true
        view.go(to: destination)
    }

    override func go(toProgress progress: Double) {
        guard let document, let page = document.page(at: Int((min(max(progress, 0), 1) * Double(document.pageCount - 1)).rounded())) else { return }
        jumping = true
        view.go(to: page)
    }

    private func loadOutline(_ document: PDFDocument) {
        var items: [OutlineItem] = []
        func walk(_ node: PDFOutline, level: Int) {
            for i in 0 ..< node.numberOfChildren {
                guard let child = node.child(at: i) else { continue }
                let title = child.label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let destination = child.destination ?? (child.action as? PDFActionGoTo)?.destination
                let page = destination?.page.map(document.index(for:))
                items.append(OutlineItem(id: items.count, title: title.isEmpty ? "Untitled section" : title, level: level, progress: page.map(progress)))
                destinations.append(destination)
                if let page { chapters.append((page, title)) }
                walk(child, level: level + 1)
            }
        }
        if let root = document.outlineRoot { walk(root, level: 0) }
        chapters.sort { $0.page < $1.page }
        outline = items
    }

    // MARK: Marks

    override func show(_ marks: [PageMark]) { self.marks = marks; draw() }

    private func draw() {
        for annotation in drawn { annotation.page?.removeAnnotation(annotation) }
        drawn = []
        for mark in marks {
            guard let place = PDFLocator(mark.locator), let lines = place.lines, let page = document?.page(at: place.page) else { continue }
            for line in lines {
                let annotation = PDFAnnotation(bounds: line, forType: mark.hasNote ? .underline : .highlight, withProperties: nil)
                annotation.color = UIColor(hex: mark.hex).withAlphaComponent(mark.hasNote ? 1 : 0.45)
                annotation.userName = mark.id
                page.addAnnotation(annotation)
                drawn.append(annotation)
            }
        }
    }

    private func select(_ action: SelectionAction) {
        guard let selection = view.currentSelection, let text = selection.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
              let page = selection.pages.first, let document else { return }
        let index = document.index(for: page)
        let lines = selection.selectionsByLine().filter { $0.pages.first == page }.map { $0.bounds(for: page) }
        view.clearSelection()
        onSelect?(action, Selection(text: text, locator: PDFLocator(page: index, lines: lines).json, chapter: chapter(at: index) ?? "Page \(index + 1)", progress: progress(index)))
    }

    // MARK: Search

    override func search(_ query: String, found: @escaping ([SearchHit]) -> Void) async {
        guard let count = document?.pageCount else { return }
        let url = url
        // A second copy of the document keeps the search off the one being displayed.
        let (stream, continuation) = AsyncStream<[(Int, String, String, String, [CGRect])]>.makeStream()
        let worker = Task.detached(priority: .userInitiated) {
            defer { continuation.finish() }
            guard let copy = PDFDocument(url: url) else { return }
            var total = 0
            for index in 0 ..< count {
                if Task.isCancelled || total >= 500 { return }
                guard let page = copy.page(at: index), let text = page.string else { continue }
                var hits: [(Int, String, String, String, [CGRect])] = []
                var from = text.startIndex
                while from < text.endIndex, let range = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], range: from ..< text.endIndex) {
                    let before = String(text[..<range.lowerBound].suffix(60)), after = String(text[range.upperBound...].prefix(90))
                    let boxes = page.selection(for: NSRange(range, in: text))?.selectionsByLine().map { $0.bounds(for: page) } ?? []
                    hits.append((index, Self.flat(before), Self.flat(String(text[range])), Self.flat(after), boxes))
                    from = range.upperBound
                }
                total += hits.count
                if !hits.isEmpty { continuation.yield(hits) }
            }
        }
        await withTaskCancellationHandler {
            var id = 0
            for await hits in stream {
                found(hits.map { hit in
                    id += 1
                    return SearchHit(id: id, chapter: chapter(at: hit.0) ?? "Page \(hit.0 + 1)", before: hit.1, match: hit.2, after: hit.3, locator: PDFLocator(page: hit.0, lines: hit.4).json)
                })
            }
        } onCancel: { worker.cancel() }
    }

    private nonisolated static func flat(_ text: String) -> String { text.replacingOccurrences(of: "\n", with: " ") }
}
