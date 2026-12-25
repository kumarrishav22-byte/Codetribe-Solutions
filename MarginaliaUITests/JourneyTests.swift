import XCTest

/// Walks the main journeys as a reader would, and keeps a screenshot of each stop.
/// Only `testDownloadARealBook` needs the internet, and it runs only when asked for.
@MainActor
final class JourneyTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
        app.launch()
    }

    private func picture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @discardableResult
    private func find(_ id: String, _ seconds: TimeInterval = 15) -> XCUIElement {
        let element = app.descendants(matching: .any)[id].firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: seconds), "Could not find \(id)")
        return element
    }

    private func tab(_ name: String) {
        let button = app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "No \(name) tab")
        button.tap()
    }

    private func skipOnboarding() { find("skip").tap(); find("settings") }

    func testOnboarding() {
        find("next"); picture("01 Welcome"); app.buttons["next"].tap()
        find("interest-philosophy").tap(); app.buttons["next"].tap()
        find("next"); picture("02 Onboarding"); app.buttons["next"].tap()
        find("next").tap()
        find("settings"); picture("03 Home")
    }

    func testReadTheHandbook() {
        skipOnboarding()
        let start = app.buttons["start-handbook"]
        for _ in 0 ..< 4 where !start.isHittable { app.swipeUp() }
        find("start-handbook").tap()
        find("page", 30)
        waitForPage("First opening") // Includes starting the web view, which is slow on a cold simulator.
        picture("04 Reader")
        app.buttons["Close book"].tap()
        Thread.sleep(forTimeInterval: 1)
        tab("Library")
        find("book-The Reader’s Handbook").tap()
        find("read").tap()
        find("page", 30)
        waitForPage("Second opening")
        app.swipeLeft(); app.swipeLeft()
        Thread.sleep(forTimeInterval: 2)
        picture("05 Reader, a chapter")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let appearance = app.buttons["Page appearance"]
        if !appearance.waitForExistence(timeout: 3) { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        XCTAssertTrue(appearance.waitForExistence(timeout: 5))
        appearance.tap()
        Thread.sleep(forTimeInterval: 1)
        picture("06 Appearance")
    }

    func testDiscoverABookAndSaveIt() {
        skipOnboarding()
        tab("Discover")
        let shelf = app.descendants(matching: .any)["subject-philosophy"].firstMatch
        for _ in 0 ..< 6 where !(shelf.exists && shelf.isHittable) { app.swipeUp() }
        picture("07 Discover")
        shelf.tap()
        let cover = app.descendants(matching: .any)["row-pg-15877"].firstMatch
        for _ in 0 ..< 6 where !(cover.exists && cover.isHittable) { app.swipeUp() }
        cover.tap()
        find("download"); picture("08 Book")
        find("status").tap()
        app.buttons["Want to read"].firstMatch.tap()
        tab("Library")
        find("book-Meditations"); picture("09 Library")
    }

    func testWriteInTheJournal() {
        skipOnboarding()
        tab("Notebook")
        find("notebook-add").tap()
        app.buttons["Journal entry"].firstMatch.tap()
        let body = find("journal-body")
        body.tap()
        body.typeText("Read a chapter by the window today.")
        picture("10 Journal")
    }

    func testSettingsOpen() {
        skipOnboarding()
        find("settings").tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        picture("11 Settings")
    }

    func testSearchFindsBooksOffline() {
        skipOnboarding()
        tab("Search")
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("meditations")
        find("row-pg-15877")
        picture("12 Search")
    }

    func testFinishingABookOpensInsights() {
        skipOnboarding()
        tab("Library")
        find("book-The Reader’s Handbook").tap()
        find("status").tap()
        app.buttons["Finished"].firstMatch.tap()
        tab("Home")
        let insights = app.descendants(matching: .any)["insights"].firstMatch
        for _ in 0 ..< 8 where !(insights.exists && insights.isHittable) { app.swipeUp() }
        insights.tap()
        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Books finished"].firstMatch.waitForExistence(timeout: 5) || app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Books finished'")).firstMatch.exists)
        picture("13 Insights")
    }

    /// The automatic build switches the whole simulator to dark before running this one.
    func testDarkModeFollowsThePhone() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PHONE_IS_DARK"] == "1", "Needs a phone already set to dark")
        skipOnboarding()
        picture("14 Home, dark")
        XCTAssertLessThan(brightness(), 0.3, "The phone is dark but the app is light")
        tab("Library")
        find("book-The Reader’s Handbook").tap()
        find("read")
        picture("16 Book, dark")
    }

    func testDarkThemeInSettings() {
        skipOnboarding()
        XCTAssertGreaterThan(brightness(), 0.7)
        find("settings").tap()
        find("theme").tap()
        app.buttons["Dark"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        picture("17 Settings, dark")
        XCTAssertLessThan(brightness(), 0.3, "Choosing Dark did not darken the app")
        tab("Discover")
        Thread.sleep(forTimeInterval: 1)
        picture("15 Discover, dark")
    }

    /// Fetches one short book from Project Gutenberg and opens it.
    func testDownloadARealBook() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LIVE_DOWNLOAD"] == "1", "Runs only when started by hand")
        skipOnboarding()
        tab("Discover")
        let shelf = app.descendants(matching: .any)["subject-philosophy"].firstMatch
        for _ in 0 ..< 6 where !(shelf.exists && shelf.isHittable) { app.swipeUp() }
        shelf.tap()
        find("row-pg-45109").tap()
        find("download").tap()
        let read = app.descendants(matching: .any)["read"].firstMatch
        if !read.waitForExistence(timeout: 90) {
            picture("18 Download failed")
            XCTFail("The book did not arrive. The page says: \(app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " | "))")
        }
        read.tap()
        // The first page of this edition is a picture of its cover.
        XCTAssertTrue(app.webViews.images.firstMatch.waitForExistence(timeout: 60) || app.webViews.staticTexts.firstMatch.exists, "The page stayed blank")
        Thread.sleep(forTimeInterval: 1)
        picture("18 A downloaded book")
        app.swipeLeft()
        app.swipeLeft()
        waitForPage("A downloaded book, turning pages")
        picture("19 A downloaded book, inside")
    }

    // MARK: Helpers

    /// Waits for text on the page and records how long that took.
    private func waitForPage(_ name: String) {
        let start = Date()
        XCTAssertTrue(app.webViews.staticTexts.firstMatch.waitForExistence(timeout: 60), "The page stayed blank")
        XCTContext.runActivity(named: String(format: "TIMING %@: page after %.1f seconds", name, Date().timeIntervalSince(start))) { _ in }
        Thread.sleep(forTimeInterval: 1)
    }

    /// How light the page background is, from 0 to 1, read near the left edge of the screen.
    private func brightness() -> CGFloat {
        guard let image = XCUIScreen.main.screenshot().image.cgImage,
              let strip = image.cropping(to: CGRect(x: 4, y: image.height / 3, width: 8, height: image.height / 3)),
              let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { XCTFail("Could not read the screen"); return 0.5 }
        context.interpolationQuality = .medium
        context.draw(strip, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        guard let pixel = context.data?.assumingMemoryBound(to: UInt8.self) else { return 0.5 }
        return (CGFloat(pixel[0]) + CGFloat(pixel[1]) + CGFloat(pixel[2])) / 765
    }
}
