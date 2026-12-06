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

    /// The folded Duo keeps its clock in a side bar on the right edge; the
    /// bubble rests there, below the clock, instead of over the page.
    func testBubbleRestsInTheDuoSideBarAndStillOpensThePanel() throws {
        let model = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? ""
        try XCTSkipUnless(model == "iPhone19,4", "only the iPhone Duo has a side bar (running on \(model))")

        let app = launch(resetBubble: true)
        let bubble = bubble(in: app)
        XCTAssertTrue(bubble.waitForExistence(timeout: 10))
        let screen = screen(of: app)
        // The bar is 84 pt wide (measured on both Duo screens): centred in it
        // the bubble sits 42 pt from the edge; over the page, ~130 pt in.
        let barWidth: CGFloat = 84
        XCTAssertEqual(bubble.frame.midX, screen.width - barWidth / 2, accuracy: 2, "bubble at \(bubble.frame) is not centred in the side bar")
        XCTAssertGreaterThan(bubble.frame.minY, 150, "bubble at \(bubble.frame) overlaps the clock")

        // Over to the left edge and back: it returns to the bar.
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        bubble.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: left)
        let onLeft = NSPredicate { _, _ in bubble.frame.midX < screen.width * 0.25 }
        wait(for: [expectation(for: onLeft, evaluatedWith: nil)], timeout: 5)

        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.6))
        bubble.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: right)
        let inBar = NSPredicate { _, _ in bubble.frame.midX > screen.width - 60 }
        wait(for: [expectation(for: inBar, evaluatedWith: nil)], timeout: 5)

        // A tap in the bar reaches the app, not the system.
        bubble.tap()
        let panel = app.descendants(matching: .any)["actionPanel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        // The open panel stays over the page, clear of the clock column.
        XCTAssertLessThanOrEqual(panel.frame.maxX, screen.width - barWidth, "panel at \(panel.frame) runs into the side bar")
    }

    private var isDuo: Bool {
        ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] == "iPhone19,4"
    }

    /// The X beside the bubble in the Duo's side bar: one tap empties the
    /// address and opens the panel with the cursor in it.
    func testSideBarClearButtonEmptiesTheEntryAndOpensThePanelForTyping() throws {
        try XCTSkipUnless(isDuo, "only the iPhone Duo has a side bar")

        let app = launch(resetBubble: true)
        let bubble = bubble(in: app)
        XCTAssertTrue(bubble.waitForExistence(timeout: 10))
        let clear = app.buttons["sideBarClearButton"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5))

        // At the bottom of the bar, the bubble right above it.
        let screen = screen(of: app)
        XCTAssertEqual(clear.frame.midX, bubble.frame.midX, accuracy: 2, "X at \(clear.frame) is not in the bubble's column")
        XCTAssertGreaterThan(clear.frame.minY, bubble.frame.maxY + 8, "X at \(clear.frame) crowds the bubble at \(bubble.frame)")
        XCTAssertGreaterThan(clear.frame.maxY, screen.height - 80, "X at \(clear.frame) is not at the bottom of the bar")
        let restingY = clear.frame.midY

        clear.tap()

        XCTAssertTrue(app.descendants(matching: .any)["actionPanel"].waitForExistence(timeout: 5))
        let field = app.descendants(matching: .any)["addressField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        // An empty field reports its placeholder as its value.
        XCTAssertEqual(field.value as? String, "Search or enter URL...", "the old address is still there")
        let focused = NSPredicate { _, _ in (field.value(forKey: "hasKeyboardFocus") as? Bool) == true }
        wait(for: [expectation(for: focused, evaluatedWith: nil)], timeout: 5)
        XCTAssertFalse(bubble.exists)

        // Typing goes straight into the field.
        app.typeText("hello")
        XCTAssertEqual(field.value as? String, "hello")

        // The X is still in the bar with the panel open: just above the
        // keyboard, far below the clock and Wi-Fi ring (which reach ~250 pt
        // on a real Duo with a Live Activity running), and it clears again.
        XCTAssertTrue(clear.exists, "the X must stay while the panel is open")
        let keyboard = app.keyboards.firstMatch
        if keyboard.waitForExistence(timeout: 3) {
            XCTAssertLessThanOrEqual(clear.frame.maxY, keyboard.frame.minY, "X at \(clear.frame) is under the keyboard at \(keyboard.frame)")
            XCTAssertGreaterThan(clear.frame.minY, keyboard.frame.minY - 80, "X at \(clear.frame) left the bottom of the bar (keyboard at \(keyboard.frame))")
        } else {
            XCTAssertEqual(clear.frame.midY, restingY, accuracy: 2, "X moved without a keyboard")
        }
        XCTAssertGreaterThan(clear.frame.minY, 255, "X at \(clear.frame) reaches the status icons")
        XCTAssertTrue(clear.isHittable)
        clear.tap()
        let emptied = NSPredicate { _, _ in (field.value as? String) == "Search or enter URL..." }
        wait(for: [expectation(for: emptied, evaluatedWith: nil)], timeout: 5)
        wait(for: [expectation(for: focused, evaluatedWith: nil)], timeout: 5)
    }

    /// With nothing in the address field the X is there all the same and
    /// opens the panel for typing.
    func testSideBarClearButtonShowsOnAnEmptyFieldToo() throws {
        try XCTSkipUnless(isDuo, "only the iPhone Duo has a side bar")

        let app = XCUIApplication()
        app.launchArguments = ["-EmberleapMinimized", "YES", "-EmberleapResetBubble", "YES"]
        app.launch()
        XCTAssertTrue(bubble(in: app).waitForExistence(timeout: 10))
        let clear = app.buttons["sideBarClearButton"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5))

        clear.tap()

        let field = app.descendants(matching: .any)["addressField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let focused = NSPredicate { _, _ in (field.value(forKey: "hasKeyboardFocus") as? Bool) == true }
        wait(for: [expectation(for: focused, evaluatedWith: nil)], timeout: 5)
    }

    /// The X is a fixture of the bar: it stays when the bubble moves to the
    /// other edge, and puts itself beside the bubble again when that returns.
    func testSideBarClearButtonStaysWhenTheBubbleLeavesTheBar() throws {
        try XCTSkipUnless(isDuo, "only the iPhone Duo has a side bar")

        let app = launch(resetBubble: true)
        let bubble = bubble(in: app)
        XCTAssertTrue(bubble.waitForExistence(timeout: 10))
        let clear = app.buttons["sideBarClearButton"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        let screen = screen(of: app)

        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        bubble.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: left)
        let onLeft = NSPredicate { _, _ in bubble.frame.midX < screen.width * 0.25 }
        wait(for: [expectation(for: onLeft, evaluatedWith: nil)], timeout: 5)
        XCTAssertTrue(clear.exists, "the X must stay in the bar")
        XCTAssertEqual(clear.frame.midX, screen.width - 42, accuracy: 2, "X at \(clear.frame) left the side bar")

        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.6))
        bubble.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: right)
        let inBar = NSPredicate { _, _ in bubble.frame.midX > screen.width - 60 }
        wait(for: [expectation(for: inBar, evaluatedWith: nil)], timeout: 5)
        let apart = NSPredicate { _, _ in !clear.frame.insetBy(dx: -8, dy: -8).intersects(bubble.frame) }
        wait(for: [expectation(for: apart, evaluatedWith: nil)], timeout: 5)
    }

    func testNoClearButtonWithoutASideBar() throws {
        try XCTSkipIf(isDuo, "the iPhone Duo has a side bar")

        let app = launch(resetBubble: true)
        XCTAssertTrue(bubble(in: app).waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["sideBarClearButton"].exists)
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
