import SwiftUI
import WebKit

// MARK: - Floating Input Bar

struct FloatingInputBar: View {
    @ObservedObject var router: URLRouter
    @Binding var showSettings: Bool
    @FocusState.Binding var isInputFocused: Bool
    /// The panel's width from `FloatingLayout`; sets how many action columns fit.
    let panelWidth: CGFloat

    var body: some View {
        VStack(spacing: 10) {
            // Result toast
            if let result = router.actionResult {
                HStack(spacing: 6) {
                    Image(systemName: result.isError ? "xmark.circle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 13))
                    Text(result.message)
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(result.isError ? Color.red : Color.green)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    (result.isError ? Color.red : Color.green).opacity(0.1)
                )
                .clipShape(Capsule())
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            // Action buttons — 2-column grid
            let actions = router.availableActions
            if !actions.isEmpty {
                ActionGrid(
                    actions: actions,
                    columnCount: ActionGrid.columnCount(
                        gridWidth: panelWidth - 2 * ActionGrid.outerPadding,
                        actionCount: actions.count
                    )
                )
                    .padding(.horizontal, ActionGrid.outerPadding)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            // Input row
            HStack(spacing: 10) {
                Image(systemName: inputIcon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 20)

                TextField("Search or enter URL...", text: $router.inputText, axis: .vertical)
                    .font(.system(size: 16))
                    .lineLimit(1...4)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .keyboardType(.webSearch)
                    .submitLabel(.search)
                    .focused($isInputFocused)
                    .onSubmit {
                        router.handleSubmit()
                    }

                // Clear button
                if !router.inputText.isEmpty {
                    Button {
                        router.clearInput()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary.opacity(0.6))
                    }
                }

                // Minimize button
                Button {
                    isInputFocused = false
                    router.toggleMinimize()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                }
                .accessibilityLabel("Minimize")
                .accessibilityIdentifier("minimizeButton")

                // Settings
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                }
                .accessibilityLabel("Settings")
                .accessibilityIdentifier("settingsButton")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .padding(.top, 10)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.12), radius: 16, y: -2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("actionPanel")
        .animation(.easeInOut(duration: 0.2), value: router.inputMode)
        .animation(.easeInOut(duration: 0.2), value: router.actionResult?.id)
    }

    private var inputIcon: String {
        switch router.inputMode {
        case .empty: return "magnifyingglass"
        case .url: return "globe"
        case .text: return "pencil"
        }
    }
}

// MARK: - Minimized Bubble

struct MinimizedBubble: View {
    /// Raised while the finger drags it around.
    var isLifted = false

    var body: some View {
        Image(systemName: "arrow.triangle.branch")
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(.primary)
            .frame(width: FloatingLayout.bubbleDiameter, height: FloatingLayout.bubbleDiameter)
            .background(.regularMaterial)
            .clipShape(Circle())
            .shadow(color: .black.opacity(isLifted ? 0.25 : 0.15), radius: isLifted ? 18 : 12, y: isLifted ? 6 : 2)
            .scaleEffect(isLifted ? 1.12 : 1)
            .contentShape(Circle())
    }
}

/// The minimized bubble, which the user can drag anywhere. On release it snaps
/// to the nearer side edge (a flick carries it across) and remembers the spot.
/// A touch that barely moves still counts as a tap and opens the panel.
struct DraggableBubble: View {
    let layout: FloatingLayout
    @Binding var placement: BubblePlacement
    let onTap: () -> Void

    /// Where the finger has the bubble right now; nil while it rests.
    @State private var dragCenter: CGPoint?

    /// Movement below this is a tap, not a drag.
    private static let tapSlop: CGFloat = 6

    var body: some View {
        let resting = layout.bubbleCenter(for: placement)
        MinimizedBubble(isLifted: dragCenter != nil)
            .gesture(dragGesture(from: resting))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Show Emberleap")
            .accessibilityHint("Opens the address bar and actions. Drag to move.")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("minimizedBubble")
            .accessibilityAction { onTap() }
            .accessibilityAction(named: placement.side == .leading ? "Move to right edge" : "Move to left edge") {
                placement.side = placement.side.opposite
            }
            .position(dragCenter ?? resting)
            .animation(.spring(response: 0.35, dampingFraction: 0.78), value: dragCenter == nil)
            .sensoryFeedback(.impact(weight: .light), trigger: placement)
    }

    // Global space: the bubble moves under the finger, so a local translation
    // would feed back on itself and jitter.
    private func dragGesture(from resting: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                let moved = hypot(value.translation.width, value.translation.height)
                guard dragCenter != nil || moved > Self.tapSlop else { return }
                dragCenter = layout.clampedBubbleCenter(
                    CGPoint(x: resting.x + value.translation.width, y: resting.y + value.translation.height)
                )
            }
            .onEnded { value in
                guard let dropped = dragCenter else {
                    onTap()
                    return
                }
                let predicted = CGPoint(
                    x: resting.x + value.predictedEndTranslation.width,
                    y: resting.y + value.predictedEndTranslation.height
                )
                placement = layout.placement(forDropAt: dropped, predictedEnd: predicted)
                dragCenter = nil
            }
    }
}

// MARK: - Action Grid

struct ActionGrid: View {
    let actions: [RouteAction]
    let columnCount: Int

    static let outerPadding: CGFloat = 12
    static let spacing: CGFloat = 8
    /// Narrowest button that still fits an icon plus "ShelfRead" (~85 pt).
    static let minimumButtonWidth: CGFloat = 96

    /// As many columns as fit (2 to 4). Wider panels get more columns so the
    /// panel stays short: one row less on the folded Duo's short outer screen,
    /// two rows on a half of the open Duo instead of four.
    static func columnCount(gridWidth: CGFloat, actionCount: Int) -> Int {
        let fitting = Int((gridWidth + spacing) / (minimumButtonWidth + spacing))
        return min(max(fitting, 2), 4, max(actionCount, 2))
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: Self.spacing), count: columnCount)
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: Self.spacing) {
            ForEach(actions) { action in
                ActionGridButton(action: action)
            }
        }
    }
}

struct ActionGridButton: View {
    let action: RouteAction
    @State private var isPressed = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: action.icon)
                .font(.system(size: 13, weight: .semibold))
            Text(action.label)
                .font(.system(size: 14, weight: .medium))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color(.systemBackground).opacity(isPressed ? 0.5 : 0.8))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .foregroundStyle(.primary)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            action.onFrameChange?(frame)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("action-\(action.id)")
        .onTapGesture { action.perform() }
        .onLongPressGesture(minimumDuration: 0.4, pressing: { pressing in
            withAnimation(.easeInOut(duration: 0.1)) { isPressed = pressing }
        }) {
            if let longPress = action.onLongPress {
                let generator = UIImpactFeedbackGenerator(style: .medium)
                generator.impactOccurred()
                longPress()
            } else {
                action.perform()
            }
        }
    }
}

// MARK: - Web Preview

struct WebPreview: UIViewRepresentable {
    let url: URL
    let onTitleLoaded: (String) -> Void
    var onURLChanged: ((URL) -> Void)?
    var onWebViewReady: ((WKWebView) -> Void)?

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.processPool = URLRouter.sharedProcessPool
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        context.coordinator.requestedURL = url
        webView.load(URLRequest(url: url))
        onWebViewReady?(webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.requestedURL != url {
            context.coordinator.requestedURL = url
            webView.load(URLRequest(url: url))
        }
        context.coordinator.onURLChanged = onURLChanged
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onTitleLoaded: onTitleLoaded, onURLChanged: onURLChanged)
    }

    class Coordinator: NSObject, WKNavigationDelegate {
        let onTitleLoaded: (String) -> Void
        var onURLChanged: ((URL) -> Void)?
        var requestedURL: URL?

        init(onTitleLoaded: @escaping (String) -> Void, onURLChanged: ((URL) -> Void)?) {
            self.onTitleLoaded = onTitleLoaded
            self.onURLChanged = onURLChanged
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if let title = webView.title, !title.isEmpty {
                DispatchQueue.main.async {
                    self.onTitleLoaded(title)
                }
            }
            // Update URL bar when user navigates within the browser
            if let currentURL = webView.url, currentURL != requestedURL {
                requestedURL = currentURL
                DispatchQueue.main.async {
                    self.onURLChanged?(currentURL)
                }
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {}
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {}
    }
}

