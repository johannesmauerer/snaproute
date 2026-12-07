import XCTest
@testable import SnapRoute

/// The address field is a plain omnibar: typing only changes the text, Go
/// opens it, and a page moving on never rewrites what is being typed.
@MainActor
final class OmnibarTests: XCTestCase {

    private let page = URL(string: "https://example.com/")!

    /// Lets the 150 ms typing debounce run.
    private func settle() async {
        try? await Task.sleep(nanoseconds: 400_000_000)
    }

    // MARK: Reading the text

    func testClassifiesAddressesSearchesAndNothing() {
        XCTAssertEqual(InputMode.classify(""), .empty)
        XCTAssertEqual(InputMode.classify("   \n"), .empty)
        XCTAssertEqual(InputMode.classify("https://example.com/a"), .url(URL(string: "https://example.com/a")!))
        XCTAssertEqual(InputMode.classify("http://example.com"), .url(URL(string: "http://example.com")!))
        XCTAssertEqual(InputMode.classify("example.com"), .url(URL(string: "https://example.com")!))
        XCTAssertEqual(InputMode.classify(" example.com/path "), .url(URL(string: "https://example.com/path")!))
        XCTAssertEqual(InputMode.classify("pizza"), .text("pizza"))
        XCTAssertEqual(InputMode.classify("what is 3.5 percent"), .text("what is 3.5 percent"))
    }

    // MARK: Typing

    func testTypingAnAddressOpensNothingAndKeepsTheText() async {
        let router = URLRouter()
        router.inputText = "example.co"
        await settle()
        XCTAssertNil(router.previewURL, "a half-typed address must not be opened")
        XCTAssertEqual(router.inputText, "example.co")

        router.inputText = "example.com"
        await settle()
        XCTAssertNil(router.previewURL)
        XCTAssertEqual(router.inputText, "example.com")
        // The actions still follow what is typed.
        XCTAssertEqual(router.inputMode, .url(URL(string: "https://example.com")!))
    }

    func testTypingOverAnOpenPageKeepsThatPage() async {
        let router = URLRouter()
        router.handleURL(page)
        await settle()

        router.inputText = "another.org"
        await settle()
        XCTAssertEqual(router.previewURL, page, "the open page stays until Go")
        XCTAssertFalse(router.fieldShowsPage)

        router.inputText = ""
        await settle()
        XCTAssertEqual(router.previewURL, page, "emptying the field by hand is not closing the page")
        XCTAssertEqual(router.inputMode, .empty)
    }

    // MARK: Go

    func testGoOpensTheTypedAddress() {
        let router = URLRouter()
        router.inputText = "example.com/docs"
        // No waiting: Go must not depend on the typing debounce.
        router.handleSubmit()
        XCTAssertEqual(router.previewURL, URL(string: "https://example.com/docs"))
        XCTAssertTrue(router.fieldShowsPage)
        XCTAssertFalse(router.isMinimized, "the actions stay up for the opened page")
    }

    func testGoKeyIsTheOneLineBreakItTypes() {
        XCTAssertEqual(URLRouter.textBeforeGoKey(old: "example.com", new: "example.com\n"), "example.com")
        // The cursor may be in the middle of the address.
        XCTAssertEqual(URLRouter.textBeforeGoKey(old: "example.com", new: "exam\nple.com"), "example.com")
        XCTAssertEqual(URLRouter.textBeforeGoKey(old: "", new: "\n"), "")
        // Ordinary typing and deleting.
        XCTAssertNil(URLRouter.textBeforeGoKey(old: "example.co", new: "example.com"))
        XCTAssertNil(URLRouter.textBeforeGoKey(old: "example.com", new: "example.co"))
        // A pasted note keeps its line breaks.
        XCTAssertNil(URLRouter.textBeforeGoKey(old: "", new: "milk\neggs"))
        XCTAssertNil(URLRouter.textBeforeGoKey(old: "list:", new: "list:\nmilk\neggs"))
    }

    func testGoOnPlainTextSearches() {
        let router = URLRouter()
        router.inputText = "best pizza nyc"
        router.handleSubmit()
        XCTAssertEqual(router.previewURL?.host, "www.google.com")
        XCTAssertTrue(router.previewURL?.query?.contains("best%20pizza%20nyc") ?? false)
    }

    func testGoOnAnEmptyFieldDoesNothing() {
        let router = URLRouter()
        router.handleSubmit()
        XCTAssertNil(router.previewURL)
    }

    // MARK: The page moving on

    func testFieldFollowsThePageWhileNobodyTypes() {
        let router = URLRouter()
        router.handleURL(URL(string: "https://example.com")!)
        router.pageDidNavigate(to: page, isEditing: false)
        XCTAssertEqual(router.inputText, "https://example.com/")
        XCTAssertEqual(router.previewURL, page)
        XCTAssertTrue(router.fieldShowsPage)
    }

    func testPageNeverRewritesTheFieldWhileTyping() {
        let router = URLRouter()
        router.handleURL(URL(string: "https://example.com")!)
        router.inputText = "exam"

        router.pageDidNavigate(to: page, isEditing: true)

        XCTAssertEqual(router.inputText, "exam", "the field was rewritten under the cursor")
        XCTAssertEqual(router.previewURL, page, "the page itself still moved on")
    }

    func testPageTitleSurvivesTheAddressSettling() {
        // The web view reports the title, then the final address.
        let router = URLRouter()
        router.handleURL(URL(string: "https://example.com")!)
        router.pageTitle = "Example Domain"
        router.pageDidNavigate(to: page, isEditing: false)
        XCTAssertEqual(router.pageTitle, "Example Domain")
    }

    // MARK: Clearing

    func testTheClearButtonsStillPutThePageAway() {
        let router = URLRouter()
        router.handleURL(page)
        router.clearInput()
        XCTAssertNil(router.previewURL)
        XCTAssertEqual(router.inputText, "")

        router.handleURL(page)
        router.isMinimized = true
        router.startNewEntry()
        XCTAssertNil(router.previewURL)
        XCTAssertFalse(router.isMinimized)
    }

    // MARK: History

    func testRecalledAddressOpensAndRecalledTextWaits() {
        let router = URLRouter()
        router.recallToInput("https://example.com/")
        XCTAssertEqual(router.previewURL, page)

        router.clearInput()
        router.recallToInput("buy milk")
        XCTAssertNil(router.previewURL)
        XCTAssertEqual(router.inputText, "buy milk")
        XCTAssertEqual(router.inputMode, .text("buy milk"))
    }
}
