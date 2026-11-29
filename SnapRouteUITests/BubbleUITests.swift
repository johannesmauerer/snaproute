import XCTest

/// The minimized bubble on a real app: a tap opens the panel, a drag moves it,
/// and the spot survives a relaunch. Run on the iPhone Duo simulator (folded)
/// and on a normal iPhone.
final class BubbleUITests: XCTestCase {

    private let page = "https://example.com"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(resetBubble: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-EmberleapOpenURL", page, "-EmberleapMinimized", "YES"]
        if resetBubble {
            app.launchArguments += ["-EmberleapResetBubble", "YES"]
        }
        app.launch()
        return app
    }

    private func bubble(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["minimizedBubble"]
    }

    private func screen(of app: XCUIApplication) -> CGRect {
        app.windows.firstMatch.frame
    }

    func testTapOnBubbleOpensThePanel() {
        let app = launch(resetBubble: true)
        let bubble = bubble(in: app)
        XCTAssertTrue(bubble.waitForExistence(timeout: 10))

        bubble.tap()

        XCTAssertTrue(app.descendants(matching: .any)["actionPanel"].waitForExistence(timeout: 5))
        XCTAssertFalse(bubble.exists, "a tap must open the panel, not start a drag")
    }

    func testBubbleStartsBottomTrailing() {
        let app = launch(resetBubble: true)
        let bubble = bubble(in: app)
        XCTAssertTrue(bubble.waitForExistence(timeout: 10))

        let screen = screen(of: app)
        XCTAssertGreaterThan(bubble.frame.midX, screen.midX)
        XCTAssertGreaterThan(bubble.frame.midY, screen.height * 0.75)
    }

    func testDraggedBubbleSnapsToTheLeftEdgeAndStaysAfterRelaunch() {
        var app = launch(resetBubble: true)
        var bubble = bubble(in: app)
        XCTAssertTrue(bubble.waitForExistence(timeout: 10))
        let screen = screen(of: app)

        let start = bubble.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let target = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4))
        start.press(forDuration: 0.1, thenDragTo: target)

        // Dropped at 30 % across: it snaps to the left edge at the height it was let go.
        let snapped = NSPredicate { _, _ in
            bubble.frame.midX < screen.width * 0.25
        }
        wait(for: [expectation(for: snapped, evaluatedWith: nil)], timeout: 5)
        XCTAssertEqual(bubble.frame.midY, screen.height * 0.4, accuracy: 60)
        let restingY = bubble.frame.midY

        // The spot is remembered.
        app.terminate()
        app = launch(resetBubble: false)
        bubble = self.bubble(in: app)
        XCTAssertTrue(bubble.waitForExistence(timeout: 10))
        XCTAssertLessThan(bubble.frame.midX, screen.width * 0.25)
        XCTAssertEqual(bubble.frame.midY, restingY, accuracy: 4)

        // And it still opens the panel from there.
        bubble.tap()
        XCTAssertTrue(app.descendants(matching: .any)["actionPanel"].waitForExistence(timeout: 5))
    }
}
