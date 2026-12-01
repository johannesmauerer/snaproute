import XCTest
@testable import SnapRoute

/// Apple only offers an app as the default browser if its Info.plist claims
/// http and https; a project regeneration that drops them would silently end that.
final class DefaultBrowserTests: XCTestCase {

    func testAppClaimsWebSchemes() throws {
        let urlTypes = try XCTUnwrap(
            Bundle(for: URLRouter.self).infoDictionary?["CFBundleURLTypes"] as? [[String: Any]],
            "app Info.plist has no URL types"
        )
        let schemes = Set(urlTypes.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] })
        XCTAssertTrue(schemes.isSuperset(of: ["http", "https"]), "claimed schemes: \(schemes.sorted())")
        XCTAssertTrue(schemes.contains("snaproute"), "the share extension still needs snaproute://")
    }

    @MainActor
    func testWebLinkFromAnotherAppOpensThePage() {
        let router = URLRouter()
        router.isMinimized = true
        let link = URL(string: "https://example.com/story")!

        router.handleURL(link)

        XCTAssertEqual(router.previewURL, link, "a default browser must load the link it was given")
        XCTAssertEqual(router.inputText, link.absoluteString)
        XCTAssertFalse(router.isMinimized)
    }

    /// "Open in Safari" must not hand a plain web link to iOS: with Emberleap
    /// as the default browser that would land back in Emberleap.
    func testOpenInSafariTargetsSafariExplicitly() {
        XCTAssertEqual(
            URLRouter.safariURL(for: URL(string: "https://example.com/a?b=1#c")!)?.absoluteString,
            "x-safari-https://example.com/a?b=1#c"
        )
        XCTAssertEqual(
            URLRouter.safariURL(for: URL(string: "http://example.com/")!)?.absoluteString,
            "x-safari-http://example.com/"
        )
        XCTAssertNil(URLRouter.safariURL(for: URL(string: "mailto:someone@example.com")!))
    }
}
