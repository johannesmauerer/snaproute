import SwiftUI
import WebKit

// MARK: - Link policy

/// Decisions WKWebView leaves to the app. Without a UI delegate WKWebView
/// silently drops every link that asks for a new window (`target="_blank"`,
/// `window.open`) and every link to a non-web scheme, which made those taps
/// do nothing: The Verge's "Sign in with Google" is a Firebase popup.
enum LinkPolicy {
    enum NewWindow: Equatable {
        /// Load it in the web view that asked. Emberleap has no tabs.
        case sameView
        /// Give the page a real window, so a sign-in popup can report back
        /// to its opener and close itself.
        case popup
    }

    /// A link the user tapped opens in place; a window a script opened
    /// (sign-in flows) becomes a popup. A popup never opens further popups.
    static func newWindow(isLinkTap: Bool, fromPopup: Bool) -> NewWindow {
        isLinkTap || fromPopup ? .sameView : .popup
    }

    private static let webSchemes: Set<String> = ["http", "https", "about", "data", "blob", "javascript", "file"]

    /// mailto:, tel:, app links and the like, which only iOS can open.
    static func isExternal(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return !webSchemes.contains(scheme)
    }

    enum ExternalAction: Equatable { case open, ask, ignore }

    /// A tap opens the other app. A page sending its own top frame there
    /// (an "Open in app" button that sets `location`) asks first, like
    /// Safari. An embedded frame doing it unprompted (ads) is ignored.
    static func external(isLinkTap: Bool, isMainFrame: Bool) -> ExternalAction {
        if isLinkTap { return .open }
        return isMainFrame ? .ask : .ignore
    }
}

// MARK: - Popup

/// A window a page opened with `window.open`, shown over the page until it
/// closes itself or the user taps Done.
struct WebPopup: Identifiable, Equatable {
    let id = UUID()
    let webView: WKWebView

    static func == (lhs: WebPopup, rhs: WebPopup) -> Bool { lhs.id == rhs.id }
}

struct WebPopupView: View {
    let popup: WebPopup
    let onClose: () -> Void
    @State private var host = ""

    var body: some View {
        NavigationStack {
            HostedWebView(webView: popup.webView)
                .ignoresSafeArea(.container, edges: .bottom)
                .navigationTitle(host)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", action: onClose)
                    }
                }
        }
        .accessibilityIdentifier("webPopup")
        .onReceive(popup.webView.publisher(for: \.url)) { url in
            host = url?.host() ?? ""
        }
    }
}

/// Shows a web view WebKit already created (a popup must be the exact
/// instance WebKit was handed back, so the page keeps its opener).
private struct HostedWebView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ webView: WKWebView, context: Context) {}
}

// MARK: - Web Preview

struct WebPreview: UIViewRepresentable {
    let url: URL
    let onTitleLoaded: (String) -> Void
    var onURLChanged: ((URL) -> Void)?
    var onWebViewReady: ((WKWebView) -> Void)?
    var onPopupOpened: ((WKWebView) -> Void)?
    var onPopupClosed: ((WKWebView) -> Void)?

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.processPool = URLRouter.sharedProcessPool
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        context.coordinator.mainWebView = webView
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
        context.coordinator.onPopupOpened = onPopupOpened
        context.coordinator.onPopupClosed = onPopupClosed
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onTitleLoaded: onTitleLoaded, onURLChanged: onURLChanged)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let onTitleLoaded: (String) -> Void
        var onURLChanged: ((URL) -> Void)?
        var onPopupOpened: ((WKWebView) -> Void)?
        var onPopupClosed: ((WKWebView) -> Void)?
        var requestedURL: URL?
        /// The page itself; any other web view reaching this coordinator is a popup.
        weak var mainWebView: WKWebView?

        init(onTitleLoaded: @escaping (String) -> Void, onURLChanged: ((URL) -> Void)?) {
            self.onTitleLoaded = onTitleLoaded
            self.onURLChanged = onURLChanged
        }

        private func isPopup(_ webView: WKWebView) -> Bool { webView !== mainWebView }

        // MARK: Navigation

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = navigationAction.request.url, LinkPolicy.isExternal(url) else { return .allow }
            let action = LinkPolicy.external(
                isLinkTap: navigationAction.navigationType == .linkActivated,
                isMainFrame: navigationAction.targetFrame?.isMainFrame ?? true
            )
            switch action {
            case .open:
                await UIApplication.shared.open(url)
            case .ask:
                if await confirm(in: webView, title: "Open in another app?", message: url.scheme ?? "", okTitle: "Open") {
                    await UIApplication.shared.open(url)
                }
            case .ignore:
                break
            }
            return .cancel
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !isPopup(webView) else { return }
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

        // MARK: New windows

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            let disposition = LinkPolicy.newWindow(
                isLinkTap: navigationAction.navigationType == .linkActivated,
                fromPopup: isPopup(webView)
            )
            switch disposition {
            case .sameView:
                webView.load(navigationAction.request)
                return nil
            case .popup:
                // WebKit requires the popup to use exactly this configuration;
                // that is what links it to its opener.
                let popup = WKWebView(frame: .zero, configuration: configuration)
                popup.navigationDelegate = self
                popup.uiDelegate = self
                onPopupOpened?(popup)
                return popup
            }
        }

        func webViewDidClose(_ webView: WKWebView) {
            guard isPopup(webView) else { return }
            onPopupClosed?(webView)
        }

        // MARK: Page dialogs
        // Without these WebKit answers for the user: alerts vanish and
        // confirm() returns false, so "Are you sure?" buttons did nothing.

        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo) async {
            guard let presenter = presenter(for: webView) else { return }
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                let alert = UIAlertController(title: frame.request.url?.host(), message: message, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in done.resume() })
                presenter.present(alert, animated: true)
            }
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo) async -> Bool {
            await confirm(in: webView, title: frame.request.url?.host(), message: message, okTitle: "OK")
        }

        func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                     defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? {
            guard let presenter = presenter(for: webView) else { return nil }
            return await withCheckedContinuation { (done: CheckedContinuation<String?, Never>) in
                let alert = UIAlertController(title: frame.request.url?.host(), message: prompt, preferredStyle: .alert)
                alert.addTextField { $0.text = defaultText }
                alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in done.resume(returning: nil) })
                alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
                    done.resume(returning: alert.textFields?.first?.text ?? "")
                })
                presenter.present(alert, animated: true)
            }
        }

        private func confirm(in webView: WKWebView, title: String?, message: String, okTitle: String) async -> Bool {
            guard let presenter = presenter(for: webView) else { return false }
            return await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
                let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in done.resume(returning: false) })
                alert.addAction(UIAlertAction(title: okTitle, style: .default) { _ in done.resume(returning: true) })
                presenter.present(alert, animated: true)
            }
        }

        /// The topmost controller in the web view's own window.
        private func presenter(for webView: WKWebView) -> UIViewController? {
            var top = webView.window?.rootViewController
            while let presented = top?.presentedViewController { top = presented }
            return top
        }
    }
}
