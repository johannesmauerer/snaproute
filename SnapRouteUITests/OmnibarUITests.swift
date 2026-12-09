import XCTest

/// The address field behaves like any browser's: typing changes nothing but
/// the text, Go opens what was typed, and the app never rewrites the field
/// under the cursor.
final class OmnibarUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments + ["-EmberleapResetBubble", "YES"]
        app.launch()
        return app
    }

    private func field(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["addressField"]
    }

    /// example.com's text, as a sign the page itself is on screen.
    private func examplePage(in app: XCUIApplication) -> XCUIElement {
        app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'documentation examples'")).firstMatch
    }

    /// Presses the keyboard's own Go key, as a thumb would. (A typed "\n"
    /// reaches the field as a pasted line break instead.)
    private func pressGo(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let keys = app.keyboards.buttons
        for name in ["Search", "search", "Go", "go", "Return", "return"] where keys[name].exists {
            keys[name].tap()
            return
        }
        XCTFail("no Go key among \(keys.allElementsBoundByIndex.map { "\($0.identifier)|\($0.label)" })", file: file, line: line)
    }

    /// Puts the cursor at the end of the address, where a tap on a long
    /// address's free space lands.
    private func focusAtEnd(_ field: XCUIElement) {
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        waitForFocus(field)
    }

    private func waitForFocus(_ field: XCUIElement) {
        let focused = NSPredicate { _, _ in (field.value(forKey: "hasKeyboardFocus") as? Bool) == true }
        wait(for: [expectation(for: focused, evaluatedWith: nil)], timeout: 5)
    }

    /// Builds 57 to 60 loaded every half-typed address and then replaced the
    /// field with the loaded page's address, so "example.com" turned into
    /// "https://example.com/" mid-word and the next keystrokes landed after
    /// the slash.
    func testTypingAnAddressLeavesTheFieldAlone() {
        let app = launch()
        let field = field(in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        waitForFocus(field)

        app.typeText("example.com")
        // Long enough for the old code to load the page and rewrite the field.
        sleep(4)
        XCTAssertEqual(field.value as? String, "example.com")
        XCTAssertEqual(app.webViews.count, 0, "typing must not open a page")

        app.typeText("/some/page")
        sleep(2)
        XCTAssertEqual(field.value as? String, "example.com/some/page")
        XCTAssertEqual(app.webViews.count, 0, "typing must not open a page")
    }

    /// A half-typed address that doesn't exist showed an error page and put
    /// that broken address, with a slash, into the field.
    func testHalfTypedAddressIsNotLoadedOrRewritten() {
        let app = launch()
        let field = field(in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        waitForFocus(field)

        app.typeText("emberleap-no-such-site.inval")
        sleep(4)
        XCTAssertEqual(field.value as? String, "emberleap-no-such-site.inval")
        XCTAssertEqual(app.webViews.count, 0)
    }

    func testGoOpensTheTypedAddress() {
        let app = launch()
        let field = field(in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        waitForFocus(field)

        app.typeText("example.com")
        pressGo(in: app)

        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 10), "Go must open the page (field: \(String(describing: field.value)))")
        XCTAssertTrue(examplePage(in: app).waitForExistence(timeout: 20))
        // Once open, the field shows the page's address, like any browser.
        let shown = NSPredicate { _, _ in (field.value as? String) == "https://example.com/" }
        wait(for: [expectation(for: shown, evaluatedWith: nil)], timeout: 10)
        XCTAssertTrue(app.descendants(matching: .any)["actionPanel"].exists, "the actions stay up for the opened page")
        XCTAssertTrue(app.descendants(matching: .any)["action-safari"].exists)
    }

    /// Between Go and the page there used to be a blank screen, for seconds
    /// on a slow connection. The Emberleap mark now sits in the centre of the
    /// screen until the page starts to show.
    func testLoadingMarkShowsInTheCentreUntilThePageArrives() {
        let app = launch()
        let field = field(in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        waitForFocus(field)
        let mark = app.descendants(matching: .any)["loadingMark"]
        XCTAssertFalse(mark.exists, "nothing is loading yet")

        // An address that never answers: the load just hangs.
        app.typeText("10.255.255.1")
        XCTAssertFalse(mark.exists, "typing must not start a load")
        pressGo(in: app)

        XCTAssertTrue(mark.waitForExistence(timeout: 3), "no loading mark after Go")
        let screen = app.windows.firstMatch.frame
        XCTAssertEqual(mark.frame.midX, screen.midX, accuracy: 2, "mark at \(mark.frame) is not centred on \(screen)")
        XCTAssertEqual(mark.frame.midY, screen.midY, accuracy: 2, "mark at \(mark.frame) is not centred on \(screen)")
        sleep(3)
        XCTAssertTrue(mark.exists, "the mark must stay while the page is still on its way")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "loading-mark"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testLoadingMarkLeavesWhenThePageShows() {
        let app = launch()
        let field = field(in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        waitForFocus(field)
        app.typeText("example.com")
        pressGo(in: app)

        XCTAssertTrue(examplePage(in: app).waitForExistence(timeout: 20))
        let mark = app.descendants(matching: .any)["loadingMark"]
        let gone = NSPredicate { _, _ in !mark.exists }
        wait(for: [expectation(for: gone, evaluatedWith: nil)], timeout: 5)
    }

    /// Editing the address of an open page keeps that page on screen until
    /// Go, and what is typed stays exactly as typed.
    func testEditingWhileAPageIsOpenKeepsThePageAndTheText() {
        let app = launch(["-EmberleapOpenURL", "https://example.com"])
        XCTAssertTrue(examplePage(in: app).waitForExistence(timeout: 20))
        let field = field(in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 5))

        focusAtEnd(field)
        app.typeText("x")
        sleep(3)

        XCTAssertEqual(field.value as? String, "https://example.com/x")
        XCTAssertTrue(examplePage(in: app).exists, "the open page must stay until Go")
    }

    /// Emptying the field by hand leaves the page alone; only the X buttons
    /// put a page away.
    func testDeletingTheTextKeepsThePage() {
        let app = launch(["-EmberleapOpenURL", "https://example.com"])
        XCTAssertTrue(examplePage(in: app).waitForExistence(timeout: 20))
        let field = field(in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 5))

        focusAtEnd(field)
        let length = (field.value as? String)?.count ?? 0
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: length))
        sleep(2)

        XCTAssertEqual(field.value as? String, "Search or enter URL...", "the field should be empty")
        XCTAssertTrue(examplePage(in: app).exists)
    }
}
