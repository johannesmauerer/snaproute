import SwiftUI

// MARK: - Bubble placement

/// Where the minimized bubble rests: the side edge it hugs and how far down
/// that edge it sits. Kept as a fraction rather than points so the same spot
/// carries over between the folded and open iPhone Duo, rotation, and iPad
/// window sizes.
struct BubblePlacement: Equatable {
    enum Side: String {
        case leading, trailing

        var opposite: Side { self == .leading ? .trailing : .leading }
    }

    var side: Side
    /// 0 is the top of the usable area, 1 the bottom.
    var verticalFraction: CGFloat

    /// Bottom trailing corner, where the bubble sat before it could move.
    static let standard = BubblePlacement(side: .trailing, verticalFraction: 1)
}

/// String form so `@AppStorage` can persist it ("trailing,0.42").
extension BubblePlacement: RawRepresentable {
    init?(rawValue: String) {
        let parts = rawValue.split(separator: ",")
        guard parts.count == 2,
              let side = Side(rawValue: String(parts[0])),
              let fraction = Double(parts[1]), fraction.isFinite else { return nil }
        self.init(side: side, verticalFraction: min(max(CGFloat(fraction), 0), 1))
    }

    var rawValue: String { "\(side.rawValue),\(Double(verticalFraction))" }
}

// MARK: - Fold geometry

/// Where iPhone Duo's fold crosses a view, in that view's own coordinates.
enum FoldGeometry {
    struct Folds: Equatable {
        /// The crease when the open Duo is held like a book.
        var vertical: ClosedRange<CGFloat>?
        /// The crease when the open Duo is turned so the fold runs across.
        var horizontal: ClosedRange<CGFloat>?
    }

    static func folds(in proxy: GeometryProxy) -> Folds {
        let size = proxy.size
        guard size.width > 0, size.height > 0 else { return Folds() }
        #if DEBUG
        if DebugLaunch.simulatesFold {
            return Folds(vertical: (size.width / 2)...(size.width / 2))
        }
        #endif
        guard #available(iOS 27.1, *) else { return Folds() }

        // Inactive regions count too: lying flat the crease reports inactive,
        // but it is still a visible line nobody wants running through a button.
        var folds = Folds()
        for region in proxy.reservedRegions(kind: .division, options: .includeInactive) {
            let frame = region.frame
            if frame.height >= frame.width,
               frame.midX > size.width * 0.25, frame.midX < size.width * 0.75 {
                folds.vertical = frame.minX...frame.maxX
            } else if frame.width > frame.height,
                      frame.midY > size.height * 0.25, frame.midY < size.height * 0.75 {
                folds.horizontal = frame.minY...frame.maxY
            }
        }
        return folds
    }
}

// MARK: - Floating layout

/// Geometry for everything that floats over the page: the action panel, the
/// minimized bubble, and the side pane that replaces sheets on the open Duo.
/// All values are in the floating layer's coordinates, which already exclude
/// the safe area (the folded Duo's side status bar, the home indicator, the
/// keyboard).
struct FloatingLayout: Equatable {
    var size: CGSize
    var verticalFold: ClosedRange<CGFloat>?
    var horizontalFold: ClosedRange<CGFloat>?

    static let bubbleDiameter: CGFloat = 52
    static let bubbleMargin: CGFloat = 20
    static let panelMargin: CGFloat = 12
    /// Past this the panel stops stretching (iPad, iPhone landscape) and sits
    /// on the bubble's side instead.
    static let maxPanelWidth: CGFloat = 560
    /// A fold only splits the layout when both halves can hold a full panel.
    static let minHalfWidth: CGFloat = 300
    /// Gap kept between the bubble and a horizontal crease.
    static let foldClearance: CGFloat = 8

    init(size: CGSize, verticalFold: ClosedRange<CGFloat>? = nil,
         horizontalFold: ClosedRange<CGFloat>? = nil) {
        self.size = size
        self.verticalFold = verticalFold
        self.horizontalFold = horizontalFold
    }

    init(proxy: GeometryProxy) {
        let folds = FoldGeometry.folds(in: proxy)
        self.init(size: proxy.size, verticalFold: folds.vertical, horizontalFold: folds.horizontal)
    }

    /// True while a vertical fold divides the layer into two usable halves:
    /// the open Duo held like a book. Panels and panes then live on one half.
    var isSplit: Bool { splitFold != nil }

    private var splitFold: ClosedRange<CGFloat>? {
        guard let fold = verticalFold else { return nil }
        let leftHalf = fold.lowerBound - 2 * Self.panelMargin
        let rightHalf = size.width - fold.upperBound - 2 * Self.panelMargin
        return min(leftHalf, rightHalf) >= Self.minHalfWidth ? fold : nil
    }

    // MARK: Panel

    /// The x-range the action panel (and, when split, the side pane) occupies.
    /// Split: the whole half on `side`, clear of the fold. Otherwise the full
    /// width, capped and pushed to `side` on wide windows.
    func panelSpan(for side: BubblePlacement.Side) -> ClosedRange<CGFloat> {
        let margin = Self.panelMargin
        if let fold = splitFold {
            switch side {
            case .leading: return margin...(fold.lowerBound - margin)
            case .trailing: return (fold.upperBound + margin)...(size.width - margin)
            }
        }
        let fullWidth = max(size.width - 2 * margin, 0)
        guard fullWidth > Self.maxPanelWidth else { return margin...(margin + fullWidth) }
        switch side {
        case .leading: return margin...(margin + Self.maxPanelWidth)
        case .trailing: return (size.width - margin - Self.maxPanelWidth)...(size.width - margin)
        }
    }

    // MARK: Bubble

    private var bubbleRadius: CGFloat { Self.bubbleDiameter / 2 }

    /// Centre positions the bubble may rest at, top to bottom.
    var bubbleYRange: ClosedRange<CGFloat> {
        let top = Self.bubbleMargin + bubbleRadius
        let bottom = size.height - Self.bubbleMargin - bubbleRadius
        return top...max(top, bottom)
    }

    func bubbleCenter(for placement: BubblePlacement) -> CGPoint {
        let inset = Self.bubbleMargin + bubbleRadius
        let x = placement.side == .leading ? inset : max(inset, size.width - inset)
        let range = bubbleYRange
        let y = range.lowerBound + placement.verticalFraction * (range.upperBound - range.lowerBound)
        return CGPoint(x: x, y: avoidingHorizontalFold(y))
    }

    /// Keeps a bubble being dragged fully on screen.
    func clampedBubbleCenter(_ point: CGPoint) -> CGPoint {
        let r = bubbleRadius
        return CGPoint(
            x: min(max(point.x, r), max(r, size.width - r)),
            y: min(max(point.y, r), max(r, size.height - r))
        )
    }

    /// Where a drag that let go at `point` comes to rest. The side follows the
    /// predicted end so a flick toward an edge lands there.
    func placement(forDropAt point: CGPoint, predictedEnd: CGPoint) -> BubblePlacement {
        let side: BubblePlacement.Side = predictedEnd.x < size.width / 2 ? .leading : .trailing
        let range = bubbleYRange
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return BubblePlacement(side: side, verticalFraction: 1) }
        let y = min(max(point.y, range.lowerBound), range.upperBound)
        return BubblePlacement(side: side, verticalFraction: (y - range.lowerBound) / span)
    }

    /// Moves a resting bubble off a horizontal crease to whichever side of it
    /// is nearer and still on screen.
    private func avoidingHorizontalFold(_ y: CGFloat) -> CGFloat {
        guard let fold = horizontalFold else { return y }
        let reach = bubbleRadius + Self.foldClearance
        guard y + reach > fold.lowerBound, y - reach < fold.upperBound else { return y }
        let range = bubbleYRange
        let candidates = [fold.lowerBound - reach, fold.upperBound + reach].filter(range.contains)
        return candidates.min { abs($0 - y) < abs($1 - y) } ?? y
    }
}

extension ClosedRange where Bound == CGFloat {
    var length: CGFloat { upperBound - lowerBound }
}
