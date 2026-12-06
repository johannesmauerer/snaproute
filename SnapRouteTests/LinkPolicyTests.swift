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

    // MARK: Load failures

    func testRealFailuresShowAnErrorPage() {
        for code in [NSURLErrorCannotFindHost, NSURLErrorNotConnectedToInternet, NSURLErrorTimedOut,
                     NSURLErrorServerCertificateUntrusted, NSURLErrorAppTransportSecurityRequiresSecureConnection] {
            XCTAssertTrue(LoadFailure.showsErrorPage(for: NSError(domain: NSURLErrorDomain, code: code)), "\(code)")
        }
    }

    func testReplacedOrHandledNavigationsShowNothing() {
        XCTAssertFalse(LoadFailure.showsErrorPage(for: NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)),
                       "the user tapped another link before this one loaded")
        XCTAssertFalse(LoadFailure.showsErrorPage(for: NSError(domain: "WebKitErrorDomain", code: 102)),
                       "the app opened another app or took the response over")
    }

    func testErrorPageNamesTheSiteAndRetriesTheSameAddress() {
        let url = URL(string: "https://example.com/a?b=1&c=<2>")!
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotFindHost, userInfo: [
            NSLocalizedDescriptionKey: "A server with the specified hostname could not be found.",
            NSURLErrorFailingURLErrorKey: url,
        ])
        XCTAssertEqual(LoadFailure.failingURL(of: error), url)
        let page = LoadFailure.page(for: url, error: error)
        XCTAssertTrue(page.contains("Couldn't open example.com"))
        XCTAssertTrue(page.contains("could not be found"))
        XCTAssertTrue(page.contains("href=\"\(url.absoluteString.replacingOccurrences(of: "&", with: "&amp;"))\""))
        XCTAssertFalse(page.contains("<2>"), "page text is escaped")
    }
}
