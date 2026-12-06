import XCTest
@testable import SnapRoute

/// The "Not secure" label for plain http pages.
@MainActor
final class PageSecurityTests: XCTestCase {

    func testOnlyPlainHTTPIsInsecure() {
        XCTAssertTrue(PageSecurity.isInsecure(URL(string: "http://example.com/")))
        XCTAssertTrue(PageSecurity.isInsecure(URL(string: "HTTP://example.com/")))
        XCTAssertFalse(PageSecurity.isInsecure(URL(string: "https://example.com/")))
        XCTAssertFalse(PageSecurity.isInsecure(URL(string: "data:text/html,hi")))
        XCTAssertFalse(PageSecurity.isInsecure(URL(string: "about:blank")))
        XCTAssertFalse(PageSecurity.isInsecure(nil))
    }

    func testLabelShowsOnlyWhileAnInsecurePageIsOpen() {
        let router = URLRouter()
        let page = URL(string: "http://example.com/")!
        router.inputMode = .url(page)
        router.previewURL = page
        XCTAssertFalse(router.showsNotSecure, "nothing until the page commits")

        router.pageIsInsecure = true
        XCTAssertTrue(router.showsNotSecure)

        router.inputMode = .text("pizza")
        XCTAssertFalse(router.showsNotSecure, "typing a search hides it")

        router.inputMode = .url(page)
        router.clearInput()
        XCTAssertFalse(router.showsNotSecure)
        XCTAssertFalse(router.pageIsInsecure, "a cleared page leaves no warning behind")
    }
}
