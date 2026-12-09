import SwiftUI

/// The Emberleap mark in gray, with a band of light climbing it from the
/// leaves to the tip of the flame: the ember leaping. One colour only (the
/// text colour, so black on a light screen and white on a dark one); the
/// mark's paper-cut layers survive as lighter and darker shades in the image.
struct LoadingMark: View {
    static let size: CGFloat = 96

    /// One climb and the pause after it.
    private static let period: TimeInterval = 1.9
    /// The share of the period the band spends climbing; the rest it rests.
    private static let climb: Double = 0.72

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    /// White on black needs more opacity than black on white to read as the
    /// same gray: at equal values the dark-mode mark all but disappeared.
    private var restingOpacity: Double { colorScheme == .dark ? 0.26 : 0.14 }
    private var litOpacity: Double { colorScheme == .dark ? 0.8 : 0.5 }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion)) { timeline in
            let seconds = timeline.date.timeIntervalSinceReferenceDate
            let progress = Self.bandProgress(at: seconds.truncatingRemainder(dividingBy: Self.period) / Self.period)
            ZStack {
                mark.opacity(restingOpacity)
                if reduceMotion {
                    // No movement: the whole mark, evenly lit.
                    mark.opacity(litOpacity * 0.5)
                } else {
                    mark.opacity(litOpacity).mask { band(progress) }
                }
            }
        }
        .frame(width: Self.size, height: Self.size)
        .accessibilityElement()
        .accessibilityLabel("Loading")
        .accessibilityIdentifier("loadingMark")
    }

    private var mark: some View {
        Image("LoadingMark")
            .resizable()
            .scaledToFit()
            .foregroundStyle(.primary)
    }

    /// Where the band is, 0 below the mark and 1 above it, for a point in the
    /// cycle (0 to 1). It eases in and out of the climb, then waits out of
    /// sight so the mark rests between leaps.
    static func bandProgress(at cycle: Double) -> Double {
        let t = min(max(cycle / climb, 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// A soft-edged band of light, a little over half the mark tall.
    private func band(_ progress: Double) -> some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let bandHeight = height * 0.62
            // From just below the mark to just above it.
            let center = height + bandHeight / 2 - progress * (height + bandHeight)
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .white, location: 0.45),
                    .init(color: .white, location: 0.55),
                    .init(color: .clear, location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            )
            .frame(width: proxy.size.width, height: bandHeight)
            .position(x: proxy.size.width / 2, y: center)
        }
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
