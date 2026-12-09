import SwiftUI

/// The three flat layers of the mark, in the order the light reaches them.
enum MarkLayer: CaseIterable {
    case deepLeaves, paleLeaves, flame

    var imageName: String {
        switch self {
        case .deepLeaves: "LoadingLeavesDark"
        case .paleLeaves: "LoadingLeavesLight"
        case .flame: "LoadingFlame"
        }
    }

    /// When in the cycle (0 to 1) this layer is brightest. The first rise
    /// starts exactly at 0 and the flame is dark again by 0.76, so the cycle
    /// wraps around with no jump.
    var peak: Double {
        switch self {
        case .deepLeaves: 0.22
        case .paleLeaves: 0.38
        case .flame: 0.54
        }
    }
}

/// The Emberleap mark in gray, lighting up layer by layer: the deep leaves,
/// the pale leaves, then the flame, which lifts a little as it brightens: the
/// ember leaping. Then the mark rests. One colour only (the text colour, so
/// black on a light screen and white on a dark one), in three flat layers cut
/// from the paper-cut icon, each its own gray. No gradients and no shading on
/// purpose: the icon's shading turned gray, and a band of light sweeping over
/// it, both read as brushed metal, the look the paper-cut icon replaced.
struct LoadingMark: View {
    static let size: CGFloat = 96

    /// One leap and the rest after it.
    static let period: TimeInterval = 2.4
    /// How far either side of its peak a layer is lit, as a share of the cycle.
    static let glowWidth: Double = 0.22
    /// How far the flame rises at its brightest, as a share of the mark's height.
    static let flameLift: CGFloat = 0.035

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    /// White on black needs more opacity than black on white to read as the
    /// same gray: at equal values the dark-mode mark all but disappeared.
    private var restingOpacity: Double { colorScheme == .dark ? 0.26 : 0.14 }
    private var litOpacity: Double { colorScheme == .dark ? 0.8 : 0.5 }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion)) { timeline in
            let seconds = timeline.date.timeIntervalSinceReferenceDate
            let cycle = seconds.truncatingRemainder(dividingBy: Self.period) / Self.period
            ZStack {
                ForEach(MarkLayer.allCases, id: \.self) { layer in
                    // Reduce Motion: every layer evenly half lit, nothing moves.
                    let glow = reduceMotion ? 0.5 : Self.glow(of: layer, at: cycle)
                    Image(layer.imageName)
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(.primary)
                        .opacity(tone(of: layer) * (restingOpacity + (litOpacity - restingOpacity) * glow))
                        .offset(y: layer == .flame ? -Self.flameLift * Self.size * glow : 0)
                }
            }
        }
        .frame(width: Self.size, height: Self.size)
        .accessibilityElement()
        .accessibilityLabel("Loading")
        .accessibilityIdentifier("loadingMark")
    }

    /// Each layer's own gray. On a light screen the flame is the palest part,
    /// as in the icon; on a dark screen it is the brightest, so it still reads
    /// as the glowing part rather than a hole.
    private func tone(of layer: MarkLayer) -> Double {
        switch (layer, colorScheme == .dark) {
        case (.deepLeaves, false): 1
        case (.paleLeaves, _): 0.72
        case (.flame, false): 0.47
        case (.deepLeaves, true): 0.5
        case (.flame, true): 1
        }
    }

    /// How lit a layer is (0 resting, 1 brightest) at a point in the cycle
    /// (0 to 1): a smooth rise and fall around the layer's peak, nothing in
    /// the last quarter of the cycle, when the whole mark rests.
    static func glow(of layer: MarkLayer, at cycle: Double) -> Double {
        let distance = abs(cycle - layer.peak) / glowWidth
        guard distance < 1 else { return 0 }
        let t = 1 - distance
        return t * t * (3 - 2 * t)
    }
}

/// The loading mark in the centre of the screen while a page is on its way.
struct PageLoadingView: View {
    /// True when nothing is on screen yet (a fresh address): the view covers
    /// the still-blank web view, which is white even in dark mode. False for
    /// a link tap, where the previous page stays visible under the mark.
    let coversPage: Bool

    /// Over an existing page the mark waits a moment, so a page that arrives
    /// at once (back, forward, a fast site) doesn't flash it.
    @State private var isShown = false
    private static let delayOverPage: TimeInterval = 0.35

    var body: some View {
        ZStack {
            if coversPage {
                Color(.systemBackground)
            }
            LoadingMark()
                .padding(22)
                .background {
                    // Over a page of any colour the mark needs ground to sit on.
                    if !coversPage {
                        Circle().fill(.regularMaterial)
                    }
                }
                .opacity(coversPage || isShown ? 1 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The page under it stays usable: scroll, tap another link.
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeIn(duration: 0.2).delay(Self.delayOverPage)) { isShown = true }
        }
    }
}

#Preview("First load") {
    PageLoadingView(coversPage: true)
}

#Preview("Over a page") {
    ZStack {
        Color.orange
        PageLoadingView(coversPage: false)
    }
}
