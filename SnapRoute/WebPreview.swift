import SwiftUI
import WebKit
import os

/// What the web view did with each navigation. Debug builds only, so page
/// addresses never reach the device log of a release build.
enum WebLog {
    #if DEBUG
    private static let logger = Logger(subsystem: "com.rawplusdry.snaproute", category: "web")
    static func note(_ message: String) {
        logger.notice("\(message, privacy: .public)")
    }
    #else
    static func note(_ message: @autoclosure () -> String) {}
    #endif
}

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

// MARK: - Load failures

/// A page that fails to load used to leave the previous page on screen with
/// no sign anything happened, so the link looked dead. Like Safari, show
/// what went wrong in place of the page.
enum LoadFailure {
    /// Failures that aren't the user's problem: a navigation replaced by
    /// another one, or one the app stopped on purpose (it opened another app
    /// or took over the response).
    static func showsErrorPage(for error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled { return false }
        if nsError.domain == "WebKitErrorDomain", [102, 204].contains(nsError.code) { return false }
        return true
    }

    static func failingURL(of error: Error) -> URL? {
        let info = (error as NSError).userInfo
        if let url = info[NSURLErrorFailingURLErrorKey] as? URL { return url }
        return (info[NSURLErrorFailingURLStringErrorKey] as? String).flatMap(URL.init(string:))
    }

    static func page(for url: URL, error: Error) -> String {
        let address = escape(url.absoluteString)
        let host = escape(url.host() ?? url.absoluteString)
        let reason = escape(error.localizedDescription)
        return """
        <!doctype html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(host)</title>
        <style>
        :root { color-scheme: light dark; }
        body { font: 17px -apple-system, sans-serif; margin: 0; padding: 30vh 28px 0; text-align: center; color: CanvasText; }
        h1 { font-size: 22px; margin: 0 0 12px; }
        p { margin: 0 0 8px; color: GrayText; overflow-wrap: anywhere; }
        a { display: inline-block; margin-top: 20px; padding: 12px 22px; border-radius: 12px;
            background: #0a84ff; color: white; text-decoration: none; font-weight: 600; }
        </style></head><body>
        <h1>Couldn't open \(host)</h1>
        <p>\(reason)</p>
        <a id="retry" href="\(address)">Try again</a>
        </body></html>
        """
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

// MARK: - Page security

/// Plain http pages travel unencrypted: anyone on the same network can read
/// what is typed into them or change the page. Safari labels them "Not
/// Secure"; Emberleap does the same once it lands on one.
enum PageSecurity {
    static func isInsecure(_ url: URL?) -> Bool {
        url?.scheme?.lowercased() == "http"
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
    /// Whether the page that just committed is plain http.
    var onSecurityChanged: ((Bool) -> Void)?
    /// A page began to load; the flag says whether a page is on screen already.
    var onLoadStarted: ((Bool) -> Void)?
    /// The new page started to show, or the load ended without one.
    var onLoadStopped: (() -> Void)?

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.processPool = URLRouter.sharedProcessPool
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        context.coordinator.mainWebView = webView
        context.coordinator.requestedURL = url
        context.coordinator.onLoadStarted = onLoadStarted
        context.coordinator.onLoadStopped = onLoadStopped
        webView.load(URLRequest(url: url))
        onWebViewReady?(webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.requestedURL != url {
            WebLog.note("updateUIView reload \(url.absoluteString) was \(context.coordinator.requestedURL?.absoluteString ?? "-")")
            context.coordinator.requestedURL = url
            webView.load(URLRequest(url: url))
        }
        context.coordinator.onURLChanged = onURLChanged
        context.coordinator.onPopupOpened = onPopupOpened
        context.coordinator.onPopupClosed = onPopupClosed
        context.coordinator.onSecurityChanged = onSecurityChanged
        context.coordinator.onLoadStarted = onLoadStarted
        context.coordinator.onLoadStopped = onLoadStopped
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
        var onSecurityChanged: ((Bool) -> Void)?
        var onLoadStarted: ((Bool) -> Void)?
        var onLoadStopped: (() -> Void)?
        /// True once this web view has put any page on screen.
        private var hasShownPage = false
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
            WebLog.note("decide \(navigationAction.navigationType.rawValue) main=\(navigationAction.targetFrame?.isMainFrame.description ?? "nil") \(navigationAction.request.url?.absoluteString ?? "-")")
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

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            WebLog.note("start \(webView.url?.absoluteString ?? "-")")
            guard !isPopup(webView) else { return }
            onLoadStarted?(hasShownPage)
        }

        /// A load that ended without a page (failed, or was replaced). When
        /// another navigation took its place the web view is still loading,
        /// and that one's own start and commit drive the mark.
        private func loadEnded(in webView: WKWebView) {
            guard !isPopup(webView) else { return }
            DispatchQueue.main.async { [weak self, weak webView] in
                guard let webView, !webView.isLoading else { return }
                self?.onLoadStopped?()
            }
        }

        // Commit, not start: redirects are over by now, so an http tracking
        // link that forwards to https is judged by the page it lands on.
        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            WebLog.note("commit \(webView.url?.absoluteString ?? "-")")
            guard !isPopup(webView) else { return }
            onSecurityChanged?(PageSecurity.isInsecure(webView.url))
            // First content is arriving: the page takes over from the mark.
            hasShownPage = true
            onLoadStopped?()
        }

        /// iOS ends the process that runs the page when memory runs low, often
        /// while Emberleap waits in the background. The web view then shows a
        /// frozen or blank page that ignores taps until it loads again.
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            WebLog.note("web content process terminated")
            if webView.url != nil {
                webView.reload()
            } else if !isPopup(webView), let requestedURL {
                webView.load(URLRequest(url: requestedURL))
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            WebLog.note("finish \(webView.url?.absoluteString ?? "-") requested=\(requestedURL?.absoluteString ?? "-")")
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

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            let nsError = error as NSError
            WebLog.note("fail \(nsError.domain) \(nsError.code) \(nsError.localizedDescription)")
            loadEnded(in: webView)
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            let nsError = error as NSError
            WebLog.note("fail provisional \(nsError.domain) \(nsError.code) \(nsError.localizedDescription)")
            guard LoadFailure.showsErrorPage(for: error),
                  let url = LoadFailure.failingURL(of: error) ?? webView.url else {
                loadEnded(in: webView)
                return
            }
            // Loaded under the failing address, so Back returns to the page the
            // link was on and "Try again" and the Safari action use the address.
            webView.loadSimulatedRequest(URLRequest(url: url), responseHTML: LoadFailure.page(for: url, error: error))
        }

        // MARK: New windows

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            WebLog.note("new window \(navigationAction.navigationType.rawValue) \(navigationAction.request.url?.absoluteString ?? "-")")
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
