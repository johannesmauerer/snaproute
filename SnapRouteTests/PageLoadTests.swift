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

    func testLightClimbsFromTheLeavesToTheFlame() {
        // Each layer is brightest at its own moment, deep leaves first.
        for layer in MarkLayer.allCases {
            XCTAssertEqual(LoadingMark.glow(of: layer, at: layer.peak), 1, accuracy: 0.0001)
        }
        let peaks = MarkLayer.allCases.map(\.peak)
        XCTAssertEqual(peaks, peaks.sorted(), "the light must climb, leaves before flame")
        XCTAssertEqual(MarkLayer.allCases.first, .deepLeaves)
        XCTAssertEqual(MarkLayer.allCases.last, .flame)
    }

    func testTheMarkRestsAfterEachLeap() {
        for step in 77...100 {
            let cycle = Double(step) / 100
            for layer in MarkLayer.allCases {
                XCTAssertEqual(LoadingMark.glow(of: layer, at: cycle), 0, "\(layer) still lit at \(cycle)")
            }
        }
    }

    func testGlowStaysInRangeAndIsSmooth() {
        for layer in MarkLayer.allCases {
            var last = LoadingMark.glow(of: layer, at: 0)
            for step in 1...1000 {
                let glow = LoadingMark.glow(of: layer, at: Double(step) / 1000)
                XCTAssertTrue((0...1).contains(glow))
                XCTAssertLessThan(abs(glow - last), 0.02, "\(layer) jumps at \(step)")
                last = glow
            }
            // No jump where the cycle starts over.
            XCTAssertEqual(LoadingMark.glow(of: layer, at: 0), LoadingMark.glow(of: layer, at: 1), accuracy: 0.0001)
        }
    }
}
