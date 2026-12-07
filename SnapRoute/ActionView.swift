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
                Image(systemName: router.showsNotSecure ? "lock.open.fill" : inputIcon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(router.showsNotSecure ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    .frame(width: 20)
                    .accessibilityHidden(true)

                // The warning sits above the address rather than beside it,
                // so the address keeps the row's full width on narrow panels.
                VStack(alignment: .leading, spacing: 2) {
                    if router.showsNotSecure {
                        NotSecureLabel()
                    }
                    TextField("Search or enter URL...", text: $router.inputText, axis: .vertical)
                        .font(.system(size: 16))
                        .lineLimit(1...4)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .keyboardType(.webSearch)
                        .submitLabel(.search)
                        .focused($isInputFocused)
                        .accessibilityIdentifier("addressField")
                        .onSubmit(submit)
                        // The Go key on a wrapping field types a line break
                        // instead of calling onSubmit (iOS 27).
                        .onChange(of: router.inputText) { old, new in
                            guard let typed = URLRouter.textBeforeGoKey(old: old, new: new) else { return }
                            router.inputText = typed
                            submit()
                        }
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
        .animation(.easeInOut(duration: 0.2), value: router.showsNotSecure)
    }

    /// Go: keyboard away, so the opened page's address can settle in the field.
    private func submit() {
        isInputFocused = false
        router.handleSubmit()
    }

    private var inputIcon: String {
        switch router.inputMode {
        case .empty: return "magnifyingglass"
        case .url: return "globe"
        case .text: return "pencil"
        }
    }
}

/// Shown over the address while the page is plain http (with an open
/// padlock in place of the globe), like Safari's "Not Secure", so nobody
/// types a password into it unaware.
struct NotSecureLabel: View {
    var body: some View {
        Text("Not secure")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.orange)
            .accessibilityIdentifier("notSecureLabel")
    }
}

// MARK: - Minimized Bubble

struct MinimizedBubble: View {
    /// Raised while the finger drags it around.
    var isLifted = false
    /// Marks a plain http page while the panel (and its label) is hidden.
    var showsNotSecure = false

    var body: some View {
        Image(systemName: "arrow.triangle.branch")
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(.primary)
            .frame(width: FloatingLayout.bubbleDiameter, height: FloatingLayout.bubbleDiameter)
            .background(.regularMaterial)
            .clipShape(Circle())
            .overlay(alignment: .topTrailing) {
                if showsNotSecure {
                    Circle()
                        .fill(.orange)
                        .frame(width: 12, height: 12)
                        .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 2))
                        .offset(x: -2, y: 2)
                }
            }
            .shadow(color: .black.opacity(isLifted ? 0.25 : 0.15), radius: isLifted ? 18 : 12, y: isLifted ? 6 : 2)
            .scaleEffect(isLifted ? 1.12 : 1)
            .contentShape(Circle())
    }
}

/// The X in iPhone Duo's side bar, always there, at the bottom of the bar
/// below the bubble's place: one tap drops the current page or text and opens
/// the panel with the keyboard up for the next entry.
struct SideBarClearButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 15, weight: .semibold))
                // Primary like the bubble's icon: secondary all but vanished
                // on the black bar in dark mode.
                .foregroundStyle(.primary)
                .frame(width: FloatingLayout.clearButtonDiameter, height: FloatingLayout.clearButtonDiameter)
                .background(.regularMaterial)
                .clipShape(Circle())
                .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Clear and start a new entry")
        .accessibilityIdentifier("sideBarClearButton")
    }
}

/// The minimized bubble, which the user can drag anywhere. On release it snaps
/// to the nearer side edge (a flick carries it across) and remembers the spot.
/// A touch that barely moves still counts as a tap and opens the panel.
struct DraggableBubble: View {
    let layout: FloatingLayout
    @Binding var placement: BubblePlacement
    var showsNotSecure = false
    let onTap: () -> Void

    /// Where the finger has the bubble right now; nil while it rests.
    @State private var dragCenter: CGPoint?

    /// Movement below this is a tap, not a drag.
    private static let tapSlop: CGFloat = 6

    var body: some View {
        let resting = layout.bubbleCenter(for: placement)
        MinimizedBubble(isLifted: dragCenter != nil, showsNotSecure: showsNotSecure)
            .gesture(dragGesture(from: resting))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Show Emberleap")
            .accessibilityValue(showsNotSecure ? "Page not secure" : "")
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
