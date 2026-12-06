import XCTest

/// Links that used to do nothing: a new-tab link, a script popup (how
/// "Sign in with Google" works on The Verge), and a confirm() dialog.
/// The page is a local fixture; only the new-tab target needs the network.
final class WebLinksUITests: XCTestCase {

    /// Also used by SplitPaneUITests.
    static let fixture = """
    <html><head><meta name="viewport" content="width=device-width"></head>
    <body style="font: 22px -apple-system; padding: 24px">
    <p><a href="https://example.com/" target="_blank">New tab link</a></p>
    <p><a href="http://example.com/">Plain http link</a></p>
    <p><a href="https://emberleap-test.invalid/">Broken link</a></p>
    <p><button onclick="openPopup()">Open popup</button></p>
    <p><button onclick="document.getElementById('answer').textContent = confirm('Proceed?') ? 'Confirmed' : 'Declined'">Ask first</button></p>
    <p id="answer">No answer</p>
    <script>
    function openPopup() {
      var w = window.open('about:blank', 'signin', 'width=400,height=600');
      w.document.write('<meta name="viewport" content="width=device-width"><body style="font: 22px -apple-system; padding: 24px"><p>Popup page</p><button onclick="window.close()">Close me</button></body>');
      w.document.close();
    }
    </script>
    </body></html>
    """

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    static var fixturePage: String {
        "data:text/html;base64," + Data(fixture.utf8).base64EncodedString()
    }

    private func launchFixture() -> XCUIApplication {
        let page = Self.fixturePage
        let app = XCUIApplication()
        app.launchArguments = ["-EmberleapOpenURL", page, "-EmberleapMinimized", "YES", "-EmberleapResetBubble", "YES"]
        app.launch()
        XCTAssertTrue(app.webViews.buttons["Open popup"].waitForExistence(timeout: 15), "fixture page didn't load")
        return app
    }

    private func attachScreenshot(named name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Needs the network: the link goes to example.com.
    func testNewTabLinkOpensInPlace() {
        let app = launchFixture()
        let link = app.webViews.links["New tab link"]
        link.tap()
        // The page itself navigated (no tabs), and no popup opened over it.
        let navigatedAway = NSPredicate(format: "exists == false")
        let result = XCTWaiter.wait(for: [expectation(for: navigatedAway, evaluatedWith: link)], timeout: 20)
        if result != .completed { attachScreenshot(named: "new-tab-link") }
        XCTAssertEqual(result, .completed, "target=_blank link should load in the same view")
        XCTAssertFalse(app.descendants(matching: .any)["webPopup"].exists)
    }

    /// Needs the network. App Transport Security used to cancel every
    /// http:// page, so these links did nothing.
    func testPlainHTTPLinkOpens() {
        let app = launchFixture()
        let link = app.webViews.links["Plain http link"]
        link.tap()
        let navigatedAway = NSPredicate(format: "exists == false")
        let result = XCTWaiter.wait(for: [expectation(for: navigatedAway, evaluatedWith: link)], timeout: 20)
        let errorPage = app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Couldn'")).firstMatch
        if result != .completed || errorPage.exists { attachScreenshot(named: "http-link") }
        XCTAssertEqual(result, .completed, "the http:// page should replace the fixture")
        XCTAssertFalse(errorPage.exists, "the http:// page should load, not fail")
    }

    /// Needs the network. Landing on an http:// page marks the bubble and
    /// shows "Not secure" in the panel; the fixture page itself is unmarked.
    func testPlainHTTPPageIsMarkedNotSecure() {
        let app = launchFixture()
        let bubble = app.descendants(matching: .any)["minimizedBubble"]
        XCTAssertTrue(bubble.waitForExistence(timeout: 5))
        XCTAssertEqual(bubble.value as? String ?? "", "", "the fixture page is not http")

        let link = app.webViews.links["Plain http link"]
        link.tap()
        let marked = NSPredicate { _, _ in (bubble.value as? String) == "Page not secure" }
        let result = XCTWaiter.wait(for: [expectation(for: marked, evaluatedWith: nil)], timeout: 20)
        if result != .completed { attachScreenshot(named: "http-not-secure") }
        XCTAssertEqual(result, .completed, "the bubble should flag the http page")

        bubble.tap()
        XCTAssertTrue(app.descendants(matching: .any)["notSecureLabel"].waitForExistence(timeout: 5))
        attachScreenshot(named: "not-secure-label")
    }

    /// A page that can't load says so instead of leaving the old page up.
    func testBrokenLinkShowsWhy() {
        let app = launchFixture()
        app.webViews.links["Broken link"].tap()
        let message = app.webViews.staticTexts["Couldn't open emberleap-test.invalid"]
        let shown = message.waitForExistence(timeout: 20)
        if !shown { attachScreenshot(named: "broken-link") }
        XCTAssertTrue(shown, "an error page should replace the silent failure")
        XCTAssertTrue(app.webViews.links["Try again"].exists)
    }

    func testScriptPopupOpensAndClosesItself() {
        let app = launchFixture()
        app.webViews.buttons["Open popup"].tap()

        let popupText = app.webViews.staticTexts["Popup page"]
        XCTAssertTrue(popupText.waitForExistence(timeout: 10), "window.open should show a popup")

        // The page closes its own window, as a sign-in popup does when done.
        // Web content in a sheet reports not-hittable to XCUITest; tap by position.
        let close = app.webViews.buttons["Close me"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let gone = NSPredicate(format: "exists == false")
        wait(for: [expectation(for: gone, evaluatedWith: popupText)], timeout: 10)
        XCTAssertTrue(app.webViews.buttons["Open popup"].isHittable, "back on the page")
    }

    func testPopupDoneButtonClosesIt() {
        let app = launchFixture()
        app.webViews.buttons["Open popup"].tap()
        XCTAssertTrue(app.webViews.staticTexts["Popup page"].waitForExistence(timeout: 10))

        app.buttons["Done"].tap()
        let gone = NSPredicate(format: "exists == false")
        wait(for: [expectation(for: gone, evaluatedWith: app.webViews.staticTexts["Popup page"])], timeout: 10)
    }

    func testConfirmShowsADialogAndPassesTheAnswer() {
        let app = launchFixture()
        app.webViews.buttons["Ask first"].tap()

        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "confirm() should show a dialog")
        XCTAssertTrue(alert.staticTexts["Proceed?"].exists)
        alert.buttons["OK"].tap()

        XCTAssertTrue(app.webViews.staticTexts["Confirmed"].waitForExistence(timeout: 5))
    }
}
