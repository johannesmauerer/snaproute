import XCTest
@testable import SnapRoute

/// Layout math for the floating panel, the draggable bubble, and the side pane
/// on iPhone Duo. Sizes are the Duo's real point sizes: folded 466 × 678 with a
/// ~84 pt status bar on the trailing edge, open 951 × 669.
final class FloatingLayoutTests: XCTestCase {

    private let folded = FloatingLayout(size: CGSize(width: 382, height: 640))
    private let openWithFold = FloatingLayout(
        size: CGSize(width: 951, height: 630),
        verticalFold: 470...481
    )

    // MARK: Panel

    func testFoldedPanelUsesTheFullWidth() {
        let span = folded.panelSpan(for: .trailing)
        XCTAssertFalse(folded.isSplit)
        XCTAssertEqual(span.lowerBound, 12)
        XCTAssertEqual(span.upperBound, 370)
        XCTAssertEqual(folded.panelSpan(for: .leading), span, "side doesn't matter when the panel fills the width")
    }

    func testOpenDuoPutsThePaneOnTheBubblesHalfClearOfTheFold() {
        XCTAssertTrue(openWithFold.isSplit)

        let left = openWithFold.paneSpan(for: .leading)
        XCTAssertEqual(left.lowerBound, 12)
        XCTAssertEqual(left.upperBound, 470 - 12)

        let right = openWithFold.paneSpan(for: .trailing)
        XCTAssertEqual(right.lowerBound, 481 + 12)
        XCTAssertEqual(right.upperBound, 951 - 12)
    }

    func testOpenDuoPanelReachesALittlePastTheFold() {
        // Its own half plus a fifth of the other one.
        let left = openWithFold.panelSpan(for: .leading)
        XCTAssertEqual(left.lowerBound, 12)
        XCTAssertEqual(left.upperBound, 481 + 0.2 * (951 - 481), accuracy: 0.001)

        let right = openWithFold.panelSpan(for: .trailing)
        XCTAssertEqual(right.lowerBound, 470 - 0.2 * 470, accuracy: 0.001)
        XCTAssertEqual(right.upperBound, 951 - 12)

        // Wide enough for four action columns on either side.
        for span in [left, right] {
            XCTAssertEqual(ActionGrid.columnCount(gridWidth: span.length - 2 * ActionGrid.outerPadding, actionCount: 8), 4)
        }
    }

    func testFoldWithHalvesTooNarrowForAPanelDoesNotSplit() {
        // A Split View window on the open Duo, or the folded screen with a
        // simulated fold: halves below the minimum fall back to full width.
        let narrow = FloatingLayout(size: CGSize(width: 500, height: 600), verticalFold: 250...250)
        XCTAssertFalse(narrow.isSplit)
        XCTAssertEqual(narrow.panelSpan(for: .trailing), 12...488)
    }

    func testWideWindowWithoutFoldCapsThePanelOnTheBubblesSide() {
        let iPad = FloatingLayout(size: CGSize(width: 1024, height: 700))
        let trailing = iPad.panelSpan(for: .trailing)
        XCTAssertEqual(trailing.length, FloatingLayout.maxPanelWidth)
        XCTAssertEqual(trailing.upperBound, 1024 - 12)

        let leading = iPad.panelSpan(for: .leading)
        XCTAssertEqual(leading.lowerBound, 12)
        XCTAssertEqual(leading.length, FloatingLayout.maxPanelWidth)
    }

    func testZeroSizeBeforeFirstLayoutDoesNotCrash() {
        let empty = FloatingLayout(size: .zero, verticalFold: 0...0)
        XCTAssertEqual(empty.panelSpan(for: .leading).length, 0)
        _ = empty.bubbleCenter(for: .standard)
        _ = empty.placement(forDropAt: .zero, predictedEnd: .zero)
    }

    // MARK: Bubble

    func testStandardPlacementRestsBottomTrailingLikeBefore() {
        let center = folded.bubbleCenter(for: .standard)
        XCTAssertEqual(center.x, 382 - 20 - 26)
        XCTAssertEqual(center.y, 640 - 20 - 26)
    }

    func testDropSnapsToTheNearerSideAndKeepsTheHeight() {
        let range = folded.bubbleYRange
        let midY = (range.lowerBound + range.upperBound) / 2
        let drop = CGPoint(x: 100, y: midY)

        let placement = folded.placement(forDropAt: drop, predictedEnd: drop)
        XCTAssertEqual(placement.side, .leading)
        XCTAssertEqual(placement.verticalFraction, 0.5, accuracy: 0.001)

        let resting = folded.bubbleCenter(for: placement)
        XCTAssertEqual(resting.x, 20 + 26)
        XCTAssertEqual(resting.y, midY, accuracy: 0.001)
    }

    func testFlickCarriesTheBubbleToTheFarSide() {
        let drop = CGPoint(x: 150, y: 300)
        let flickedRight = CGPoint(x: 600, y: 300)
        XCTAssertEqual(folded.placement(forDropAt: drop, predictedEnd: flickedRight).side, .trailing)
    }

    func testDropAboveOrBelowTheUsableAreaClampsToTheEnds() {
        XCTAssertEqual(folded.placement(forDropAt: CGPoint(x: 10, y: -80), predictedEnd: .zero).verticalFraction, 0)
        XCTAssertEqual(folded.placement(forDropAt: CGPoint(x: 10, y: 5000), predictedEnd: .zero).verticalFraction, 1)
    }

    func testPlacementCarriesOverWhenTheDuoOpens() {
        // Dragged to the left edge, a third of the way down, while folded…
        let placement = BubblePlacement(side: .leading, verticalFraction: 1.0 / 3)
        // …it is still on the left edge, a third of the way down, when open.
        let open = openWithFold.bubbleCenter(for: placement)
        let range = openWithFold.bubbleYRange
        XCTAssertEqual(open.x, 46)
        XCTAssertEqual(open.y, range.lowerBound + (range.upperBound - range.lowerBound) / 3, accuracy: 0.001)
    }

    func testBubbleNeverRestsOnAHorizontalFold() {
        // Open Duo turned so the crease runs across the screen.
        let turned = FloatingLayout(size: CGSize(width: 669, height: 900), horizontalFold: 445...455)
        let onTheCrease = BubblePlacement(side: .trailing, verticalFraction: 0.5)
        let center = turned.bubbleCenter(for: onTheCrease)
        let reach = FloatingLayout.bubbleDiameter / 2 + FloatingLayout.foldClearance
        XCTAssertTrue(center.y + reach <= 445 || center.y - reach >= 455, "bubble at \(center.y) overlaps the fold")
    }

    func testDraggedBubbleStaysOnScreen() {
        let clamped = folded.clampedBubbleCenter(CGPoint(x: -50, y: 900))
        XCTAssertEqual(clamped.x, 26)
        XCTAssertEqual(clamped.y, 640 - 26)
    }

    // MARK: Side bar (iPhone Duo)

    /// Folded Duo: the layer spans the 84 pt side bar on the trailing edge.
    private let foldedWithBar = FloatingLayout(
        size: CGSize(width: 466, height: 640),
        sideBar: .init(side: .trailing, width: 84)
    )

    func testPanelStaysOverThePageNotTheSideBar() {
        XCTAssertEqual(foldedWithBar.pageSpan, 0...382)
        XCTAssertEqual(foldedWithBar.panelSpan(for: .trailing), 12...370)
    }

    func testBubbleOnTheBarsSideRestsInTheBar() {
        XCTAssertTrue(foldedWithBar.bubbleRestsInSideBar(on: .trailing))
        let center = foldedWithBar.bubbleCenter(for: .standard)
        XCTAssertEqual(center.x, 466 - 42, "centred in the bar")
        // Above the X at the bottom of the bar: margin 20, X 44, gap 12.
        XCTAssertEqual(center.y, 640 - 20 - 44 - 12 - 26)
    }

    func testBubbleInTheBarStaysBelowTheClock() {
        let top = foldedWithBar.bubbleCenter(for: BubblePlacement(side: .trailing, verticalFraction: 0))
        XCTAssertEqual(top.y - FloatingLayout.bubbleDiameter / 2, FloatingLayout.sideBarStatusClearance)
    }

    func testBubbleOnTheOtherSideFloatsOverThePage() {
        XCTAssertFalse(foldedWithBar.bubbleRestsInSideBar(on: .leading))
        let center = foldedWithBar.bubbleCenter(for: BubblePlacement(side: .leading, verticalFraction: 0))
        XCTAssertEqual(center.x, 46)
        XCTAssertEqual(center.y, 46, "over the page the full height is usable")
    }

    func testDropOnTheRightHalfOfThePageLandsInTheBar() {
        let drop = CGPoint(x: 250, y: 400)
        let placement = foldedWithBar.placement(forDropAt: drop, predictedEnd: drop)
        XCTAssertEqual(placement.side, .trailing)
        let resting = foldedWithBar.bubbleCenter(for: placement)
        XCTAssertEqual(resting.x, 466 - 42)
        XCTAssertEqual(resting.y, 400, accuracy: 0.001, "keeps the height it was let go at")
    }

    func testDropHigherThanTheClockLineClampsBelowIt() {
        let drop = CGPoint(x: 440, y: 60)
        let placement = foldedWithBar.placement(forDropAt: drop, predictedEnd: drop)
        XCTAssertEqual(placement.verticalFraction, 0)
    }

    func testDraggedBubbleMayEnterTheBar() {
        let clamped = foldedWithBar.clampedBubbleCenter(CGPoint(x: 470, y: 300))
        XCTAssertEqual(clamped.x, 466 - 26)
    }

    func testBarTooNarrowOrTooShortKeepsTheBubbleOverThePage() {
        let narrow = FloatingLayout(size: CGSize(width: 420, height: 640), sideBar: .init(side: .trailing, width: 38))
        XCTAssertFalse(narrow.bubbleRestsInSideBar(on: .trailing))
        XCTAssertEqual(narrow.bubbleCenter(for: .standard).x, 382 - 46)

        // Keyboard up on the folded Duo: no room below the clock.
        let short = FloatingLayout(size: CGSize(width: 466, height: 220), sideBar: .init(side: .trailing, width: 84))
        XCTAssertFalse(short.bubbleRestsInSideBar(on: .trailing))
        XCTAssertEqual(short.bubbleCenter(for: .standard).x, 382 - 46)
    }

    func testBarOnTheLeadingEdgeWorksTheSame() {
        let layout = FloatingLayout(size: CGSize(width: 466, height: 640), sideBar: .init(side: .leading, width: 84))
        XCTAssertEqual(layout.pageSpan, 84...466)
        XCTAssertEqual(layout.panelSpan(for: .leading), 96...454)
        XCTAssertEqual(layout.bubbleCenter(for: BubblePlacement(side: .leading, verticalFraction: 1)).x, 42)
        XCTAssertEqual(layout.bubbleCenter(for: .standard).x, 466 - 46)
    }

    func testOpenDuoWithTheBarSplitsThePageNotTheBar() {
        // Open like a book (951 wide), bar on the right, fold in the middle.
        let open = FloatingLayout(
            size: CGSize(width: 951, height: 669),
            verticalFold: 475...476,
            sideBar: .init(side: .trailing, width: 84)
        )
        XCTAssertTrue(open.isSplit)
        XCTAssertEqual(open.paneSpan(for: .trailing), (476 + 12)...(867 - 12))
        XCTAssertEqual(open.panelSpan(for: .trailing).lowerBound, 475 - 0.2 * 475, accuracy: 0.001)
        XCTAssertEqual(open.panelSpan(for: .trailing).upperBound, 867 - 12)
        XCTAssertEqual(open.bubbleCenter(for: .standard).x, 951 - 42)
    }

    // MARK: Side bar clear button

    func testClearButtonSitsAtTheBottomOfTheBar() throws {
        let clear = try XCTUnwrap(foldedWithBar.sideBarClearButtonCenter)
        XCTAssertEqual(clear.x, 466 - 42, "centred in the bar")
        XCTAssertEqual(clear.y, 640 - 20 - 22)
    }

    func testBubbleInTheBarRestsRightAboveTheClearButton() throws {
        let clear = try XCTUnwrap(foldedWithBar.sideBarClearButtonCenter)
        let lowest = foldedWithBar.bubbleCenter(for: .standard)
        XCTAssertEqual(lowest.x, clear.x, "same column")
        // Button radius 22, gap 12, bubble radius 26.
        XCTAssertEqual(lowest.y, clear.y - 60)
    }

    func testNoClearButtonWithoutASideBar() {
        XCTAssertNil(folded.sideBarClearButtonCenter)
        // Nor in a bar narrower than the button.
        let narrow = FloatingLayout(size: CGSize(width: 420, height: 640), sideBar: .init(side: .trailing, width: 38))
        XCTAssertNil(narrow.sideBarClearButtonCenter)
    }

    /// The real folded Duo with the keyboard up leaves 413 pt, and a Live
    /// Activity plus a Focus icon push the clock and Wi-Fi ring down to about
    /// 250 pt. Build 59 put the X under the ring there.
    func testClearButtonStaysBelowTheStatusIconsWithTheKeyboardUp() throws {
        let keyboardUp = FloatingLayout(size: CGSize(width: 466, height: 413), sideBar: .init(side: .trailing, width: 84))
        let clear = try XCTUnwrap(keyboardUp.sideBarClearButtonCenter)
        XCTAssertEqual(clear.y, 413 - 20 - 22, "just above the keyboard")
        XCTAssertGreaterThanOrEqual(clear.y - 22, 250, "X reaches into the status icons")
    }

    func testClearButtonHidesRatherThanCoverTheStatusIcons() {
        for height in stride(from: CGFloat(100), through: 700, by: 7) {
            let layout = FloatingLayout(size: CGSize(width: 466, height: height), sideBar: .init(side: .trailing, width: 84))
            guard let clear = layout.sideBarClearButtonCenter else { continue }
            XCTAssertGreaterThanOrEqual(clear.y - 22, FloatingLayout.sideBarStatusClearance, "at height \(height)")
            XCTAssertEqual(clear.y + 22, height - FloatingLayout.bubbleMargin, "at height \(height)")
        }
        // 324 pt is the least that fits the X below the line.
        XCTAssertNil(FloatingLayout(size: CGSize(width: 466, height: 323), sideBar: .init(side: .trailing, width: 84)).sideBarClearButtonCenter)
        XCTAssertNotNil(FloatingLayout(size: CGSize(width: 466, height: 324), sideBar: .init(side: .trailing, width: 84)).sideBarClearButtonCenter)
    }

    func testBubbleNeverOverlapsTheClearButton() {
        for height in stride(from: CGFloat(300), through: 700, by: 10) {
            let layout = FloatingLayout(size: CGSize(width: 466, height: height), sideBar: .init(side: .trailing, width: 84))
            guard let clear = layout.sideBarClearButtonCenter, layout.bubbleRestsInSideBar(on: .trailing) else { continue }
            for step in 0...10 {
                let bubble = layout.bubbleCenter(for: BubblePlacement(side: .trailing, verticalFraction: CGFloat(step) / 10))
                XCTAssertLessThanOrEqual(bubble.y + 26 + FloatingLayout.clearButtonGap, clear.y - 22, "at height \(height), step \(step)")
                XCTAssertGreaterThanOrEqual(bubble.y - 26, FloatingLayout.sideBarStatusClearance, "at height \(height), step \(step)")
            }
        }
    }

    func testShortBarKeepsTheClearButtonAndSendsTheBubbleOverThePage() {
        // Room for the X below the status icons, not for the bubble as well.
        let short = FloatingLayout(size: CGSize(width: 466, height: 340), sideBar: .init(side: .trailing, width: 84))
        XCTAssertNotNil(short.sideBarClearButtonCenter)
        XCTAssertFalse(short.bubbleRestsInSideBar(on: .trailing))
        XCTAssertEqual(short.bubbleCenter(for: .standard).x, 382 - 46)
    }

    func testOpenDuoKeepsTheClearButtonInTheBarToo() throws {
        let open = FloatingLayout(
            size: CGSize(width: 951, height: 669),
            verticalFold: 475...476,
            sideBar: .init(side: .trailing, width: 84)
        )
        let clear = try XCTUnwrap(open.sideBarClearButtonCenter)
        XCTAssertEqual(clear.x, 951 - 42)
        XCTAssertEqual(clear.y, 669 - 20 - 22)
        XCTAssertEqual(open.bubbleCenter(for: .standard).y, clear.y - 60)
    }

    func testClearButtonStaysOffAHorizontalCrease() throws {
        // A crease running across the very bottom of the bar.
        let layout = FloatingLayout(
            size: CGSize(width: 466, height: 640),
            horizontalFold: 600...604,
            sideBar: .init(side: .trailing, width: 84)
        )
        // At the bottom (598) it would lie on the crease: it moves up past
        // it, its edge 8 pt clear like the bubble's, and the bubble follows.
        let clear = try XCTUnwrap(layout.sideBarClearButtonCenter)
        XCTAssertEqual(clear.y, 600 - 8 - 22)
        XCTAssertEqual(layout.bubbleCenter(for: .standard).y, clear.y - 60)
    }

    // MARK: Persistence

    func testPlacementRoundTripsThroughItsStoredString() {
        let placement = BubblePlacement(side: .leading, verticalFraction: 0.25)
        XCTAssertEqual(BubblePlacement(rawValue: placement.rawValue), placement)
    }

    func testCorruptStoredPlacementIsRejected() {
        XCTAssertNil(BubblePlacement(rawValue: ""))
        XCTAssertNil(BubblePlacement(rawValue: "middle,0.5"))
        XCTAssertNil(BubblePlacement(rawValue: "leading,nan"))
        XCTAssertEqual(BubblePlacement(rawValue: "trailing,7")?.verticalFraction, 1, "out-of-range fractions clamp")
    }

    // MARK: Action grid

    func testActionColumnsGrowWithThePanel() {
        // Folded Duo: panel 358 wide, grid 334.
        XCTAssertEqual(ActionGrid.columnCount(gridWidth: 334, actionCount: 8), 3)
        // Half of the open Duo: panel ~446, grid ~422.
        XCTAssertEqual(ActionGrid.columnCount(gridWidth: 422, actionCount: 8), 4)
        // Never more than four, never fewer than two.
        XCTAssertEqual(ActionGrid.columnCount(gridWidth: 900, actionCount: 8), 4)
        XCTAssertEqual(ActionGrid.columnCount(gridWidth: 150, actionCount: 8), 2)
    }

    func testFewActionsKeepTheirTwoColumnLook() {
        // Empty input shows only History; it keeps its half-width button.
        XCTAssertEqual(ActionGrid.columnCount(gridWidth: 422, actionCount: 1), 2)
        XCTAssertEqual(ActionGrid.columnCount(gridWidth: 422, actionCount: 3), 3)
    }
}
