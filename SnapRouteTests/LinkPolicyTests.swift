import XCTest
@testable import SnapRoute

final class LinkPolicyTests: XCTestCase {

    func testTappedNewTabLinkOpensInPlace() {
        XCTAssertEqual(LinkPolicy.newWindow(isLinkTap: true, fromPopup: false), .sameView)
    }

    func testScriptWindowBecomesAPopup() {
        // Firebase signInWithPopup, "Sign in with Google/Apple" buttons.
        XCTAssertEqual(LinkPolicy.newWindow(isLinkTap: false, fromPopup: false), .popup)
    }

    func testPopupsNeverStackFurtherPopups() {
        XCTAssertEqual(LinkPolicy.newWindow(isLinkTap: false, fromPopup: true), .sameView)
        XCTAssertEqual(LinkPolicy.newWindow(isLinkTap: true, fromPopup: true), .sameView)
    }

    func testWebSchemesStayInTheBrowser() {
        for link in ["https://www.theverge.com", "http://example.com", "about:blank",
                     "data:text/html,hi", "blob:https://x.com/1", "javascript:void(0)"] {
            XCTAssertFalse(LinkPolicy.isExternal(URL(string: link)!), link)
        }
    }

    func testOtherSchemesGoToIOS() {
        for link in ["mailto:a@b.com", "tel:+15551234", "sms:+15551234", "itms-apps://apps.apple.com/app/id1",
                     "zoomus://zoom.us/join", "obsidian://open?vault=x", "MAILTO:A@B.COM"] {
            XCTAssertTrue(LinkPolicy.isExternal(URL(string: link)!), link)
        }
    }

    func testExternalLinksOpenOnTapAskOnRedirectIgnoreFromFrames() {
        XCTAssertEqual(LinkPolicy.external(isLinkTap: true, isMainFrame: true), .open)
        XCTAssertEqual(LinkPolicy.external(isLinkTap: true, isMainFrame: false), .open)
        XCTAssertEqual(LinkPolicy.external(isLinkTap: false, isMainFrame: true), .ask)
        XCTAssertEqual(LinkPolicy.external(isLinkTap: false, isMainFrame: false), .ignore, "ads in frames can't launch apps")
    }
}
