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

    func testOpenDuoPutsThePanelOnTheBubblesHalfClearOfTheFold() {
        XCTAssertTrue(openWithFold.isSplit)

        let left = openWithFold.panelSpan(for: .leading)
        XCTAssertEqual(left.lowerBound, 12)
        XCTAssertEqual(left.upperBound, 470 - 12)

        let right = openWithFold.panelSpan(for: .trailing)
        XCTAssertEqual(right.lowerBound, 481 + 12)
        XCTAssertEqual(right.upperBound, 951 - 12)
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
