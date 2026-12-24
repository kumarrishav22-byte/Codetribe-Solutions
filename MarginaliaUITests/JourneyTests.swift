import XCTest

/// Walks the main journeys as a reader would, and keeps a screenshot of each stop.
/// None of them need the internet.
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
        // The page draws itself in a web view, which is slow to start on a cold simulator.
        XCTAssertTrue(app.webViews.staticTexts.firstMatch.waitForExistence(timeout: 60), "The page stayed blank")
        Thread.sleep(forTimeInterval: 1)
        picture("04 Reader")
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
        picture("13 Insights")
    }

    func testDarkMode() {
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        skipOnboarding()
        picture("14 Home, dark")
        tab("Discover")
        Thread.sleep(forTimeInterval: 1)
        picture("15 Discover, dark")
        tab("Library")
        find("book-The Reader’s Handbook").tap()
        find("read")
        picture("16 Book, dark")
    }
}
