import Foundation
import Observation
import ReadiumNavigator
import ReadiumShared
import ReadiumStreamer
import UIKit

// Readium also exports `Link`, `Locator`, `Color` and `Subject`. SwiftUI stays out of this file
// so that none of them can be confused with the framework's own.

private enum PublicationLoader {
    static func open(_ url: URL) async throws -> Publication {
        guard let file = FileURL(url: url) else { throw ImportError.damaged }
        let client = DefaultHTTPClient()
        let retriever = AssetRetriever(httpClient: client)
        let opener = PublicationOpener(parser: DefaultPublicationParser(httpClient: client, assetRetriever: retriever, pdfFactory: DefaultPDFDocumentFactory()))
        guard case let .success(asset) = await retriever.retrieve(url: file, mediaType: .epub),
              case let .success(publication) = await opener.open(asset: asset, allowUserInteraction: false)
        else { throw ImportError.damaged }
        guard !publication.isRestricted else { throw ImportError.protected }
        guard !publication.readingOrder.isEmpty else { throw ImportError.damaged }
        return publication
    }
}

enum EPUBInspector {
    @MainActor
    static func inspect(_ url: URL) async throws -> BookInspection {
        let publication = try await PublicationLoader.open(url)
        defer { publication.close() }
        var result = BookInspection()
        result.title = publication.metadata.title
        result.author = publication.metadata.authors.map(\.name).joined(separator: ", ")
        result.summary = publication.metadata.description?.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        result.subjects = publication.metadata.subjects.map(\.name)
        if case let .success(image?) = await publication.coverFitting(maxSize: CGSize(width: 900, height: 1350)) {
            result.cover = image.jpegData(compressionQuality: 0.82)
        }
        result.wordCount = await words(in: publication).values.reduce(0, +)
        result.pageCount = Pace.pages(words: result.wordCount)
        return result
    }

    /// Words per chapter file, keyed by its address.
    static func words(in publication: Publication) async -> [String: Int] {
        var counts: [String: Int] = [:]
        for link in publication.readingOrder {
            guard let resource = publication.get(link), case let .success(html) = await resource.read().asString() else { continue }
            counts[link.url().string] = await Task.detached(priority: .utility) { WordCounter.count(html: html) }.value
        }
        return counts
    }
}

@MainActor
final class EPUBEngine: ReadingEngine {
    private let url: URL
    private var publication: Publication?
    private var navigator: EPUBNavigatorViewController?
    private var host: EPUBHostController?
    private var pageTurner: DirectionalNavigationAdapter?
    private var links: [Link] = []
    private var chapterWords: [String: Int] = [:]
    private var jumping = true
    private var marks: [PageMark] = []

    init(url: URL) { self.url = url }

    override var viewController: UIViewController? { host }

    override func open(at saved: String?, style: ReadingStyle) async {
        do {
            let publication = try await PublicationLoader.open(url)
            let start = saved.flatMap { try? Locator(jsonString: $0) }
            let navigator = try EPUBNavigatorViewController(
                publication: publication,
                initialLocation: start,
                config: .init(
                    preferences: Self.preferences(style),
                    editingActions: [
                        EditingAction(title: "Highlight", action: #selector(EPUBHostController.highlightSelection)),
                        EditingAction(title: "Note", action: #selector(EPUBHostController.noteSelection)),
                        EditingAction(title: "Save quote", action: #selector(EPUBHostController.quoteSelection)),
                        .copy, .lookup, .translate, .share,
                    ],
                    // Each chapter held ready runs its own web process. Fewer of them lets the first page appear sooner.
                    preloadPreviousPositionCount: 1,
                    preloadNextPositionCount: 2,
                    decorationTemplates: HTMLDecorationTemplate.defaultTemplates(alpha: 0.34, experimentalPositioning: true)
                )
            )
            navigator.delegate = self
            // Taps near the edges turn pages; anything they leave alone toggles the controls.
            let turner = DirectionalNavigationAdapter(
                pointerPolicy: .init(types: [.mouse, .touch], edges: .horizontal, ignoreWhileScrolling: true),
                animatedTransition: !UIAccessibility.isReduceMotionEnabled
            )
            turner.bind(to: navigator)
            navigator.addObserver(.activate { [weak self] _ in self?.onTapPage?(); return true })
            navigator.observeDecorationInteractions(inGroup: "marks") { [weak self] event in self?.onTapMark?(event.decoration.id) }

            self.publication = publication
            self.navigator = navigator
            pageTurner = turner
            host = EPUBHostController(navigator: navigator) { [weak self] in self?.select($0) }
            draw()
            phase = .ready

            await loadOutline(publication)
            chapterWords = await EPUBInspector.words(in: publication)
        } catch {
            phase = .failed((error as? ImportError ?? .damaged).localizedDescription)
        }
    }

    override func close() {
        publication?.close()
        publication = nil
    }

    private func loadOutline(_ publication: Publication) async {
        guard case let .success(contents) = await publication.tableOfContents() else { return }
        var items: [OutlineItem] = [], flat: [Link] = []
        func walk(_ links: [Link], level: Int) {
            for link in links {
                let title = link.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                items.append(OutlineItem(id: flat.count, title: title.isEmpty ? "Untitled section" : title, level: level))
                flat.append(link)
                walk(link.children, level: level + 1)
            }
        }
        walk(contents.isEmpty ? publication.readingOrder : contents, level: 0)
        links = flat
        outline = items
        for i in flat.indices {
            if let progress = await publication.locate(flat[i])?.locations.totalProgression, outline.indices.contains(i) { outline[i].progress = progress }
        }
    }

    override func chapterMinutesLeft(pagesPerMinute: Double) -> Double? {
        guard let href = navigator?.currentLocation?.href.string, let words = chapterWords[href], let done = position.chapterProgress else { return nil }
        return Double(words) / Pace.wordsPerPage * (1 - done) / pagesPerMinute
    }

    // MARK: Appearance

    private static func preferences(_ style: ReadingStyle) -> EPUBPreferences {
        EPUBPreferences(
            backgroundColor: Color(rawValue: Int(style.theme.page)),
            columnCount: .auto,
            fontFamily: style.font.family.map(FontFamily.init(rawValue:)),
            fontSize: style.size,
            fontWeight: style.bold ? 1.5 : nil,
            hyphens: style.justified,
            lineHeight: style.lineHeight,
            pageMargins: style.margins,
            publisherStyles: false,
            scroll: style.flow == .scroll,
            textAlign: style.justified ? .justify : .start,
            textColor: Color(rawValue: Int(style.theme.text)),
            theme: style.theme.isDark ? .dark : .light
        )
    }

    override func apply(_ style: ReadingStyle) {
        jumping = true // Reflowing moves the page without anyone having read it.
        navigator?.submitPreferences(Self.preferences(style))
    }

    // MARK: Movement

    override func currentLocator() -> String? { navigator?.currentLocation.flatMap { try? $0.jsonString() } }

    private func jump(_ move: @escaping (EPUBNavigatorViewController) async -> Void) {
        guard let navigator else { return }
        jumping = true
        Task { await move(navigator) }
    }

    override func go(toLocator json: String) {
        guard let locator = try? Locator(jsonString: json) else { return }
        jump { _ = await $0.go(to: locator, options: .none) }
    }

    override func go(to item: OutlineItem) {
        guard links.indices.contains(item.id) else { return }
        let link = links[item.id]
        jump { _ = await $0.go(to: link, options: .none) }
    }

    override func go(toProgress progress: Double) {
        jump { [publication] navigator in
            guard let locator = await publication?.locate(progression: min(max(progress, 0), 1)) else { return }
            _ = await navigator.go(to: locator, options: .none)
        }
    }

    // MARK: Marks

    override func show(_ marks: [PageMark]) { self.marks = marks; draw() }

    private func draw() {
        navigator?.apply(decorations: marks.compactMap { mark in
            guard let locator = try? Locator(jsonString: mark.locator) else { return nil }
            // An underline beneath the tint shows that a note is attached.
            return Decoration(id: mark.id, locator: locator, style: .highlight(tint: UIColor(hex: mark.hex), isActive: mark.hasNote))
        }, in: "marks")
    }

    private func select(_ action: SelectionAction) {
        guard let locator = navigator?.currentSelection?.locator, let json = try? locator.jsonString(),
              let text = locator.text.highlight?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return }
        navigator?.clearSelection()
        onSelect?(action, Selection(text: text, locator: json, chapter: position.chapter, progress: locator.locations.totalProgression ?? position.progress))
    }

    // MARK: Search

    override func search(_ query: String, found: @escaping ([SearchHit]) -> Void) async {
        guard let publication, case let .success(results) = await publication.search(query: query) else { return }
        var count = 0
        while !Task.isCancelled, count < 500, case let .success(page?) = await results.next() {
            let hits = page.locators.compactMap { locator -> SearchHit? in
                guard let json = try? locator.jsonString() else { return nil }
                count += 1
                let text = locator.text.sanitized()
                return SearchHit(id: count, chapter: locator.title, before: String((text.before ?? "").suffix(60)), match: text.highlight ?? query, after: String((text.after ?? "").prefix(90)), locator: json)
            }
            found(hits)
        }
    }
}

extension EPUBEngine: EPUBNavigatorDelegate {
    func navigator(_: Navigator, locationDidChange locator: Locator) {
        guard let json = try? locator.jsonString() else { return }
        var next = ReadingPosition()
        next.progress = locator.locations.totalProgression ?? position.progress
        next.chapter = locator.title ?? position.chapter
        next.chapterProgress = locator.locations.progression
        let continuous = !jumping
        jumping = false
        position = next
        onMove?(next, json, continuous)
    }

    func navigator(_: Navigator, didJumpTo _: Locator) { jumping = true }
    func navigator(_: Navigator, presentError _: NavigatorError) {}

    func navigatorContentInset(_: VisualNavigator) -> UIEdgeInsets? {
        // Fixed insets keep the text still while the controls and status bar come and go.
        let safe = host?.view.window?.safeAreaInsets ?? .zero
        return UIEdgeInsets(top: max(safe.top, 20) + 14, left: safe.left, bottom: max(safe.bottom, 12) + 26, right: safe.right)
    }
}

/// Sits in the responder chain above the web view, so the selection menu can reach the app.
final class EPUBHostController: UIViewController {
    private let navigator: EPUBNavigatorViewController
    private let onAction: (SelectionAction) -> Void

    init(navigator: EPUBNavigatorViewController, onAction: @escaping (SelectionAction) -> Void) {
        self.navigator = navigator
        self.onAction = onAction
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder _: NSCoder) { fatalError("Not used with storyboards") }

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(navigator)
        navigator.view.frame = view.bounds
        navigator.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(navigator.view)
        navigator.didMove(toParent: self)
    }

    @objc func highlightSelection() { onAction(.highlight) }
    @objc func noteSelection() { onAction(.note) }
    @objc func quoteSelection() { onAction(.quote) }
}
