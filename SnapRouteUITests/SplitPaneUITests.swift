import XCTest

/// The open iPhone Duo layout, with the fold simulated: History opens as a pane
/// on the bubble's half instead of a sheet across the crease, and closing it
/// brings the panel back on that same half. Needs a window wide enough to
/// split (an iPad, or the Duo in an open-size resize session); skips otherwise.
final class SplitPaneUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testHistoryOpensOnOneHalfAndDoneBringsThePanelBackThere() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "-EmberleapOpenURL", "https://example.com",
            "-EmberleapSimulateFold", "YES",
            "-EmberleapResetBubble", "YES",
            "-EmberleapShow", "history",
        ]
        app.launch()

        let screen = app.windows.firstMatch.frame
        try XCTSkipIf(screen.width < 700, "window too narrow to split (\(screen.width) pt)")

        let historyBar = app.navigationBars["History"]
        XCTAssertTrue(historyBar.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(historyBar.frame.minX, screen.midX, "History pane should sit on the trailing half")

        let panel = app.descendants(matching: .any)["actionPanel"]
        XCTAssertFalse(panel.exists, "the pane replaces the panel on its half")

        historyBar.buttons["Done"].tap()

        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        XCTAssertFalse(historyBar.exists)
        // Back on the bubble's half, reaching only a little past the fold.
        XCTAssertGreaterThan(panel.frame.midX, screen.midX, "panel should come back on the bubble's half")
        XCTAssertLessThan(panel.frame.minX, screen.midX, "panel should reach a little past the fold")
        XCTAssertGreaterThan(panel.frame.minX, screen.width * 0.35, "panel should not reach far into the other half")
        XCTAssertLessThanOrEqual(panel.frame.maxX, screen.maxX)
    }

    func testPagePopupOpensOnOneHalf() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "-EmberleapOpenURL", WebLinksUITests.fixturePage,
            "-EmberleapSimulateFold", "YES",
            "-EmberleapResetBubble", "YES",
        ]
        app.launch()

        let screen = app.windows.firstMatch.frame
        try XCTSkipIf(screen.width < 700, "window too narrow to split (\(screen.width) pt)")

        let open = app.webViews.buttons["Open popup"]
        XCTAssertTrue(open.waitForExistence(timeout: 15))
        open.tap()

        let popupText = app.webViews.staticTexts["Popup page"]
        XCTAssertTrue(popupText.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(popupText.frame.minX, screen.midX, "popup should sit on the bubble's half, not across the fold")
    }
}
