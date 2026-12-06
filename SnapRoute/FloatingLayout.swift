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

// MARK: - Side bar

/// Reports which side edge holds the system's vertical bar: the strip on
/// iPhone Duo with the clock and status icons, where iOS also puts an app's
/// toolbars. Nil on every other device.
struct SideBarEdgeReader: ViewModifier {
    @Binding var edge: BubblePlacement.Side?

    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.modifier(ToolbarEdgeReader(edge: $edge))
        } else {
            content
        }
    }
}

@available(iOS 27.1, *)
private struct ToolbarEdgeReader: ViewModifier {
    @Environment(\.toolbarVerticalEdge) private var toolbarEdge
    @Binding var edge: BubblePlacement.Side?

    func body(content: Content) -> some View {
        content.onChange(of: toolbarEdge, initial: true) { _, newEdge in
            edge = newEdge.map { $0 == .leading ? .leading : .trailing }
        }
    }
}

// MARK: - Floating layout

/// Geometry for everything that floats over the page: the action panel, the
/// minimized bubble, and the side pane that replaces sheets on the open Duo.
/// All values are in the floating layer's coordinates. The layer excludes the
/// safe area (the home indicator, the keyboard) except the Duo's side bar,
/// which it adds back so the bubble can rest there instead of over the page.
struct FloatingLayout: Equatable {
    /// The system's vertical bar inside the layer, on iPhone Duo.
    struct SideBar: Equatable {
        var side: BubblePlacement.Side
        var width: CGFloat
    }

    var size: CGSize
    var verticalFold: ClosedRange<CGFloat>?
    var horizontalFold: ClosedRange<CGFloat>?
    var sideBar: SideBar?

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
    /// On the open Duo the panel reaches this share of the other half past the
    /// fold: one half alone left the address cramped and the actions in three
    /// columns, while most of the other half stays in view.
    static let foldOverreach: CGFloat = 0.2
    /// The clock and status icons fill the top of the Duo's side bar: about
    /// 150 pt on the outer screen when idle, about 250 pt with a Live Activity
    /// pill and a Focus icon above the clock (measured on a real Duo). No API
    /// reports how far down they reach (`reservedRegions(kind: .occlusion)`
    /// comes back empty), so the bubble and the X stay below this line.
    static let sideBarStatusClearance: CGFloat = 260
    /// The X that sits beside a bubble resting in the side bar.
    static let clearButtonDiameter: CGFloat = 44
    /// Wide enough that a tap meant for the bubble doesn't clear the page.
    static let clearButtonGap: CGFloat = 12

    init(size: CGSize, verticalFold: ClosedRange<CGFloat>? = nil,
         horizontalFold: ClosedRange<CGFloat>? = nil, sideBar: SideBar? = nil) {
        self.size = size
        self.verticalFold = verticalFold
        self.horizontalFold = horizontalFold
        self.sideBar = sideBar
    }

    /// `sideBarEdge` comes from `SideBarEdgeReader`. The proxy must respect
    /// the safe area: it then covers just the page and reports the bar as its
    /// inset on that edge (a view that extends under the bar reports zero).
    /// The layer is the page plus the bar; place it with `pageOffset`.
    init(proxy: GeometryProxy, sideBarEdge: BubblePlacement.Side?) {
        let folds = FoldGeometry.folds(in: proxy)
        var bar: SideBar?
        if let edge = sideBarEdge {
            let width = edge == .leading ? proxy.safeAreaInsets.leading : proxy.safeAreaInsets.trailing
            if width > 0 { bar = SideBar(side: edge, width: width) }
        }
        // Fold regions come in the page's coordinates; a leading bar moves
        // the page right inside the layer.
        let shift = bar?.side == .leading ? bar?.width ?? 0 : 0
        self.init(
            size: CGSize(width: proxy.size.width + (bar?.width ?? 0), height: proxy.size.height),
            verticalFold: folds.vertical.map { ($0.lowerBound + shift)...($0.upperBound + shift) },
            horizontalFold: folds.horizontal,
            sideBar: bar
        )
    }

    /// Where the layer starts relative to the page: left of it by the bar's
    /// width when the bar is on the leading edge.
    var pageOffset: CGFloat {
        sideBar?.side == .leading ? -(sideBar?.width ?? 0) : 0
    }

    /// The x-range over the page: the whole layer minus the side bar.
    var pageSpan: ClosedRange<CGFloat> {
        let width = max(size.width, 0)
        guard let bar = sideBar else { return 0...width }
        switch bar.side {
        case .leading: return min(bar.width, width)...width
        case .trailing: return 0...max(width - bar.width, 0)
        }
    }

    /// True while a vertical fold divides the page into two usable halves:
    /// the open Duo held like a book. Panes then live on one half.
    var isSplit: Bool { splitFold != nil }

    private var splitFold: ClosedRange<CGFloat>? {
        guard let fold = verticalFold else { return nil }
        let page = pageSpan
        let leftHalf = fold.lowerBound - page.lowerBound - 2 * Self.panelMargin
        let rightHalf = page.upperBound - fold.upperBound - 2 * Self.panelMargin
        return min(leftHalf, rightHalf) >= Self.minHalfWidth ? fold : nil
    }

    // MARK: Panel

    /// The x-range the action panel occupies. Split: the half on `side` and a
    /// little of the other half past the fold. Otherwise the full width,
    /// capped and pushed to `side` on wide windows.
    func panelSpan(for side: BubblePlacement.Side) -> ClosedRange<CGFloat> {
        let margin = Self.panelMargin
        let page = pageSpan
        if let fold = splitFold {
            switch side {
            case .leading:
                let reach = Self.foldOverreach * (page.upperBound - fold.upperBound)
                return (page.lowerBound + margin)...(fold.upperBound + reach)
            case .trailing:
                let reach = Self.foldOverreach * (fold.lowerBound - page.lowerBound)
                return (fold.lowerBound - reach)...(page.upperBound - margin)
            }
        }
        let fullWidth = max(page.length - 2 * margin, 0)
        guard fullWidth > Self.maxPanelWidth else {
            return (page.lowerBound + margin)...(page.lowerBound + margin + fullWidth)
        }
        switch side {
        case .leading: return (page.lowerBound + margin)...(page.lowerBound + margin + Self.maxPanelWidth)
        case .trailing: return (page.upperBound - margin - Self.maxPanelWidth)...(page.upperBound - margin)
        }
    }

    /// The x-range of the side pane (History, Settings, page popups) on the
    /// open Duo: the whole half on `side`, clear of the fold. A pane is a full
    /// screen of its own, so unlike the panel it never crosses the crease.
    func paneSpan(for side: BubblePlacement.Side) -> ClosedRange<CGFloat> {
        guard let fold = splitFold else { return panelSpan(for: side) }
        let margin = Self.panelMargin
        let page = pageSpan
        switch side {
        case .leading: return (page.lowerBound + margin)...(fold.lowerBound - margin)
        case .trailing: return (fold.upperBound + margin)...(page.upperBound - margin)
        }
    }

    // MARK: Bubble

    private var bubbleRadius: CGFloat { Self.bubbleDiameter / 2 }

    /// Centre positions the bubble may rest at over the page, top to bottom.
    var bubbleYRange: ClosedRange<CGFloat> {
        let top = Self.bubbleMargin + bubbleRadius
        let bottom = size.height - Self.bubbleMargin - bubbleRadius
        return top...max(top, bottom)
    }

    /// Centre positions in the side bar, below the clock and above the X.
    /// Nil when the bar is too short for that (the keyboard is up on the
    /// folded Duo).
    private var sideBarYRange: ClosedRange<CGFloat>? {
        let top = Self.sideBarStatusClearance + bubbleRadius
        var bottom = size.height - Self.bubbleMargin - bubbleRadius
        if let clear = sideBarClearButtonCenter {
            bottom = clear.y - Self.clearButtonDiameter / 2 - Self.clearButtonGap - bubbleRadius
        }
        return top <= bottom ? top...bottom : nil
    }

    /// The side bar, when a bubble resting on `side` goes into it.
    private func sideBarHolding(_ side: BubblePlacement.Side) -> SideBar? {
        guard let bar = sideBar, bar.side == side,
              bar.width >= Self.bubbleDiameter, sideBarYRange != nil else { return nil }
        return bar
    }

    /// True when a bubble resting on `side` sits in the Duo's side bar.
    func bubbleRestsInSideBar(on side: BubblePlacement.Side) -> Bool {
        sideBarHolding(side) != nil
    }

    /// Centre positions the bubble may rest at on `side`, top to bottom.
    func bubbleYRange(for side: BubblePlacement.Side) -> ClosedRange<CGFloat> {
        if sideBarHolding(side) != nil, let range = sideBarYRange { return range }
        return bubbleYRange
    }

    func bubbleCenter(for placement: BubblePlacement) -> CGPoint {
        let range = bubbleYRange(for: placement.side)
        let y = range.lowerBound + placement.verticalFraction * range.length
        return CGPoint(x: bubbleX(for: placement.side), y: avoidingHorizontalFold(y, within: range))
    }

    private func bubbleX(for side: BubblePlacement.Side) -> CGFloat {
        if let bar = sideBarHolding(side) {
            return side == .leading ? bar.width / 2 : size.width - bar.width / 2
        }
        let inset = Self.bubbleMargin + bubbleRadius
        let page = pageSpan
        switch side {
        case .leading: return page.lowerBound + inset
        case .trailing: return max(page.lowerBound + inset, page.upperBound - inset)
        }
    }

    /// Centre of the X in the Duo's side bar, which is there whenever the bar
    /// is: at the bottom of the bar, the bubble's place right above it. The
    /// bottom is the one spot that is always free. The clock and status icons
    /// grow downward from the top by an amount no API reports (a Live
    /// Activity and a Focus icon push them from ~150 pt to ~250 pt), and with
    /// the keyboard up the bar is short, so anything placed relative to the
    /// top or the bubble ends up under the Wi-Fi ring.
    /// Nil without a bar, or with one too narrow or too short for it.
    var sideBarClearButtonCenter: CGPoint? {
        let radius = Self.clearButtonDiameter / 2
        let top = Self.sideBarStatusClearance + radius
        var y = size.height - Self.bubbleMargin - radius
        if let fold = horizontalFold {
            // Off a crease running across the very bottom: up past it.
            let reach = radius + Self.foldClearance
            if y + reach > fold.lowerBound, y - reach < fold.upperBound { y = fold.lowerBound - reach }
        }
        guard let bar = sideBar, bar.width >= Self.clearButtonDiameter, y >= top else { return nil }
        return CGPoint(x: bar.side == .leading ? bar.width / 2 : size.width - bar.width / 2, y: y)
    }

    /// Keeps a bubble being dragged fully on screen (the side bar included).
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
        let page = pageSpan
        let side: BubblePlacement.Side = predictedEnd.x < (page.lowerBound + page.upperBound) / 2 ? .leading : .trailing
        let range = bubbleYRange(for: side)
        guard range.length > 0 else { return BubblePlacement(side: side, verticalFraction: 1) }
        let y = min(max(point.y, range.lowerBound), range.upperBound)
        return BubblePlacement(side: side, verticalFraction: (y - range.lowerBound) / range.length)
    }

    /// Moves a resting bubble off a horizontal crease to whichever side of it
    /// is nearer and still within `range`.
    private func avoidingHorizontalFold(_ y: CGFloat, within range: ClosedRange<CGFloat>) -> CGFloat {
        guard let fold = horizontalFold else { return y }
        let reach = bubbleRadius + Self.foldClearance
        guard y + reach > fold.lowerBound, y - reach < fold.upperBound else { return y }
        let candidates = [fold.lowerBound - reach, fold.upperBound + reach].filter(range.contains)
        return candidates.min { abs($0 - y) < abs($1 - y) } ?? y
    }
}

extension ClosedRange where Bound == CGFloat {
    var length: CGFloat { upperBound - lowerBound }
}
