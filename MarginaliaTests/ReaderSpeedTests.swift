import WebKit
import XCTest
@testable import Marginalia

/// Times how long a book takes to show its first page, beside a bare web page on the same machine.
/// The pair tells a slow reader apart from a slow simulator.
@MainActor
final class ReaderSpeedTests: XCTestCase {
    private var window: UIWindow!

    override func setUp() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.makeKeyAndVisible()
    }

    override func tearDown() async throws { window.isHidden = true; window = nil }

    private final class LoadWatcher: NSObject, WKNavigationDelegate {
        let done: () -> Void
        init(done: @escaping () -> Void) { self.done = done }
        func webView(_: WKWebView, didFinish _: WKNavigation!) { done() }
    }

    private final class Weak {
        weak var value: EPUBEngine?
        init(_ value: EPUBEngine?) { self.value = value }
    }

    private func blankPage() async -> TimeInterval {
        let start = Date(), loaded = expectation(description: "A bare web page")
        let watcher = LoadWatcher { loaded.fulfill() }
        let page = UIViewController(), web = WKWebView(frame: window.bounds)
        web.navigationDelegate = watcher
        page.view.addSubview(web)
        window.rootViewController = page
        web.loadHTMLString("<p>One line</p>", baseURL: nil)
        await fulfillment(of: [loaded], timeout: 90)
        withExtendedLifetime(watcher) {}
        return Date().timeIntervalSince(start)
    }

    func testABookOpensAndIsReleased() async throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: Handbook.resource, withExtension: "epub"))
        for round in 1 ... 3 {
            let bare = await blankPage()
            let shown = expectation(description: "The first page")
            shown.assertForOverFulfill = false
            let start = Date()
            var engine: EPUBEngine? = EPUBEngine(url: url)
            let remaining = Weak(engine)
            engine?.onMove = { _, _, _ in shown.fulfill() }
            let opening = Task { [engine] in await engine?.open(at: nil, style: ReadingStyle()) }
            while engine?.phase == .loading { try await Task.sleep(for: .milliseconds(20)) }
            let parsed = Date().timeIntervalSince(start)
            XCTAssertEqual(engine?.phase, .ready)
            window.rootViewController = engine?.viewController
            await fulfillment(of: [shown], timeout: 90)
            let page = Date().timeIntervalSince(start)
            await opening.value
            print(String(format: "TIMING round %d: bare web page %.1f s, book parsed %.1f s, first page %.1f s, outline done %.1f s", round, bare, parsed, page, Date().timeIntervalSince(start)))

            window.rootViewController = UIViewController()
            engine?.close()
            engine = nil
            for _ in 0 ..< 50 where remaining.value != nil { try await Task.sleep(for: .milliseconds(100)) }
            XCTAssertNil(remaining.value, "A closed book stays in memory")
        }
    }
}
