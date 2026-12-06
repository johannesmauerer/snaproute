import SwiftUI

struct ContentView: View {
    @ObservedObject var router: URLRouter
    @State private var showSettings = false
    @FocusState private var isInputFocused: Bool
    /// Where the user last left the minimized bubble.
    @AppStorage("emberleap.bubblePlacement") private var bubblePlacement = BubblePlacement.standard
    /// True while the open iPhone Duo's fold splits the screen. History and
    /// Settings then open as a pane on one half instead of a sheet across the fold.
    @State private var isSplit = false
    /// The edge with iPhone Duo's side bar (clock, status icons); nil elsewhere.
    /// The floating layer reaches over it so the bubble can rest there.
    @State private var sideBarEdge: BubblePlacement.Side?

    private enum Pane: Equatable { case history, settings, popup }

    private var activePane: Pane? {
        if router.popup != nil { return .popup }
        if showSettings { return .settings }
        if router.showHistory { return .history }
        return nil
    }

    var body: some View {
        ZStack {
            webLayer

            // Stays inside the safe area so the proxy reports the side bar's
            // width; the layer then reaches over the bar by itself.
            GeometryReader { proxy in
                let layout = FloatingLayout(proxy: proxy, sideBarEdge: sideBarEdge)
                floatingLayer(layout)
                    .offset(x: layout.pageOffset)
            }
            .onGeometryChange(for: Bool.self) {
                FloatingLayout(proxy: $0, sideBarEdge: sideBarEdge).isSplit
            } action: { split in
                isSplit = split
            }
        }
        .modifier(SideBarEdgeReader(edge: $sideBarEdge))
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: router.isMinimized)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: activePane)
        .sheet(isPresented: sheetBinding($showSettings)) {
            settingsView
        }
        .sheet(isPresented: sheetBinding($router.showHistory)) {
            historyView
        }
        .sheet(isPresented: sheetBinding(popupIsOpen)) {
            popupView
        }
        .onOpenURL { url in
            router.handleURL(url)
        }
        .onChange(of: router.focusInputToken) { _, _ in
            isInputFocused = true
        }
        .onAppear {
            #if DEBUG
            applyDebugLaunch()
            #endif
            if router.previewURL == nil {
                isInputFocused = true
            }
        }
    }

    // MARK: - Layers

    @ViewBuilder
    private var webLayer: some View {
        if let url = router.previewURL {
            WebPreview(url: url, onTitleLoaded: { title in
                router.pageTitle = title
            }, onURLChanged: { newURL in
                // Record the page visit in history
                if router.previewURL != newURL {
                    HistoryStore.add(HistoryEntry(
                        id: UUID(),
                        url: newURL.absoluteString,
                        title: router.pageTitle,
                        text: nil,
                        action: "visit",
                        timestamp: Date()
                    ))
                }
                router.inputText = newURL.absoluteString
                router.previewURL = newURL
                router.inputMode = .url(newURL)
                router.pageTitle = nil
            }, onWebViewReady: { webView in
                router.webView = webView
            }, onPopupOpened: { popup in
                router.showPopup(popup)
            }, onPopupClosed: { popup in
                router.closePopup(popup)
            }, onSecurityChanged: { insecure in
                router.pageIsInsecure = insecure
            })
            .ignoresSafeArea(.keyboard)
            .ignoresSafeArea(.container)
        } else {
            Color(.systemBackground)
                .ignoresSafeArea()
        }
    }

    /// The panel, the bubble, and (open Duo) the side pane. Everything sits on
    /// the bubble's side: on the open Duo the pane takes that whole half and
    /// the panel reaches a little past the fold, and the user picks the half
    /// by dragging the bubble.
    @ViewBuilder
    private func floatingLayer(_ layout: FloatingLayout) -> some View {
        let span = layout.panelSpan(for: bubblePlacement.side)
        let paneSpan = layout.paneSpan(for: bubblePlacement.side)
        let paneCoversPanel = layout.isSplit && activePane != nil

        ZStack(alignment: .topLeading) {
            // Always in the Duo's side bar, panel open or not. Only History,
            // Settings and page popups put it away: clearing the page under
            // them would go unseen (and break a sign-in popup's opener).
            if activePane == nil, let center = layout.sideBarClearButtonCenter {
                SideBarClearButton { router.startNewEntry() }
                    .position(center)
                    .transition(.opacity)
            }

            if router.isMinimized {
                DraggableBubble(layout: layout, placement: $bubblePlacement,
                                showsNotSecure: router.showsNotSecure) {
                    router.toggleMinimize()
                }
                .transition(.scale.combined(with: .opacity))
            } else if !paneCoversPanel {
                FloatingInputBar(
                    router: router,
                    showSettings: $showSettings,
                    isInputFocused: $isInputFocused,
                    panelWidth: span.length
                )
                .frame(width: span.length)
                .padding(.leading, span.lowerBound)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if layout.isSplit, let pane = activePane {
                paneView(pane)
                    .background(Color(.systemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .shadow(color: .black.opacity(0.15), radius: 20, y: 4)
                    .frame(width: paneSpan.length)
                    .padding(.leading, paneSpan.lowerBound)
                    .padding(.vertical, FloatingLayout.panelMargin)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(width: layout.size.width, height: layout.size.height)
    }

    // MARK: - History and Settings

    @ViewBuilder
    private func paneView(_ pane: Pane) -> some View {
        switch pane {
        case .history: historyView
        case .settings: settingsView
        case .popup: popupView
        }
    }

    @ViewBuilder
    private var popupView: some View {
        if let popup = router.popup {
            WebPopupView(popup: popup) { router.closePopup() }
        }
    }

    private var popupIsOpen: Binding<Bool> {
        Binding(
            get: { router.popup != nil },
            set: { open in if !open { router.closePopup() } }
        )
    }

    private var settingsView: some View {
        SettingsView(onDismiss: {
            router.reloadSettings()
            showSettings = false
        })
    }

    private var historyView: some View {
        HistoryView(onSelect: { text in
            router.recallToInput(text)
        }, onClose: {
            router.showHistory = false
        })
    }

    /// Presents `flag` as a sheet only while the screen isn't split. When the
    /// Duo opens with a sheet up, the sheet goes away but `flag` stays set, so
    /// the same view reappears as the side pane (and the reverse on closing).
    private func sheetBinding(_ flag: Binding<Bool>) -> Binding<Bool> {
        Binding(
            get: { flag.wrappedValue && !isSplit },
            set: { presented in
                if !presented && !isSplit { flag.wrappedValue = false }
            }
        )
    }

    #if DEBUG
    private func applyDebugLaunch() {
        if DebugLaunch.resetsBubble { bubblePlacement = .standard }
        if let url = DebugLaunch.openURL {
            if url.scheme == "data" {
                // UI-test fixture pages; links never arrive with this scheme.
                // The address field must be filled too, or input detection
                // sees it empty a moment later and clears the preview.
                router.inputText = url.absoluteString
                router.previewURL = url
                router.inputMode = .url(url)
            } else {
                router.handleURL(url)
            }
        }
        if DebugLaunch.startsMinimized { router.isMinimized = true }
        switch DebugLaunch.showsOnLaunch {
        case "history": router.showHistory = true
        case "settings": showSettings = true
        default: break
        }
    }
    #endif
}
