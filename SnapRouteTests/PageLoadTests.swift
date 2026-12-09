import XCTest
@testable import SnapRoute

/// When the loading mark shows: from Go (or a link tap) until the page
/// starts to appear.
@MainActor
final class PageLoadTests: XCTestCase {

    private let page = URL(string: "https://example.com/")!

    func testGoOnAnEmptyScreenShowsTheMarkAtOnce() {
        let router = URLRouter()
        XCTAssertEqual(router.pageLoad, .idle)
        router.inputText = "example.com"
        router.handleSubmit()
        // Before the web view even exists: no blank moment after Go.
        XCTAssertEqual(router.pageLoad, .first)
    }

    func testAnIncomingLinkShowsTheMarkAtOnce() {
        let router = URLRouter()
        router.handleURL(page)
        XCTAssertEqual(router.pageLoad, .first)
    }

    func testMarkLeavesWhenThePageStartsToShow() {
        let router = URLRouter()
        router.handleURL(page)
        router.pageStartedLoading(showingPage: false)
        XCTAssertEqual(router.pageLoad, .first)
        router.pageStoppedLoading()
        XCTAssertEqual(router.pageLoad, .idle)
    }

    func testLinkTapKeepsTheOldPageUnderTheMark() {
        let router = URLRouter()
        router.handleURL(page)
        router.pageStoppedLoading()

        router.pageStartedLoading(showingPage: true)
        XCTAssertEqual(router.pageLoad, .next)
        router.pageStoppedLoading()
        XCTAssertEqual(router.pageLoad, .idle)
    }

    func testClearingThePagePutsTheMarkAway() {
        let router = URLRouter()
        router.handleURL(page)
        XCTAssertEqual(router.pageLoad, .first)
        router.clearInput()
        XCTAssertEqual(router.pageLoad, .idle)
    }

    func testTypingNeverShowsTheMark() async {
        let router = URLRouter()
        router.inputText = "example.com"
        try? await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertEqual(router.pageLoad, .idle)
    }

    func testBandClimbsOnceThenRests() {
        XCTAssertEqual(LoadingMark.bandProgress(at: 0), 0)
        XCTAssertEqual(LoadingMark.bandProgress(at: 0.36), 0.5, accuracy: 0.001, "halfway up at half the climb")
        XCTAssertEqual(LoadingMark.bandProgress(at: 0.72), 1, accuracy: 0.001)
        XCTAssertEqual(LoadingMark.bandProgress(at: 0.9), 1, "out of sight while the mark rests")
        var last = -1.0
        for step in 0...100 {
            let progress = LoadingMark.bandProgress(at: Double(step) / 100)
            XCTAssertGreaterThanOrEqual(progress, last, "the band must never move back down")
            last = progress
        }
    }
}
