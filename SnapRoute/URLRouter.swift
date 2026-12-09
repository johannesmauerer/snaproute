import Foundation
import SwiftUI
import WebKit
import Combine

enum InputMode: Equatable {
    case empty
    case text(String)
    case url(URL)

    static func == (lhs: InputMode, rhs: InputMode) -> Bool {
        switch (lhs, rhs) {
        case (.empty, .empty): return true
        case (.text(let a), .text(let b)): return a == b
        case (.url(let a), .url(let b)): return a == b
        default: return false
        }
    }

    /// What the address field's text is: nothing, a web address, or plain
    /// text (a search, a note). Only reads the text; opening a page is Go's
    /// job, never typing's.
    static func classify(_ text: String) -> InputMode {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }

        // Explicit http/https URL
        if let url = URL(string: trimmed),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https",
           url.host != nil {
            return .url(url)
        }

        // Domain-like: has dot, no spaces → prepend https://
        if !trimmed.contains(" "), trimmed.contains("."),
           let url = URL(string: "https://\(trimmed)"),
           url.host != nil {
            return .url(url)
        }

        return .text(trimmed)
    }
}

/// Whether a page is on its way, for the loading mark.
enum PageLoad: Equatable {
    /// Nothing is loading, or the new page has started to show.
    case idle
    /// Loading with nothing to show yet (a fresh address): the mark has the
    /// whole screen.
    case first
    /// Loading while the previous page is still on screen (a link tap).
    case next
}

struct RouteAction: Identifiable {
    let id: String
    let label: String
    let icon: String
    let perform: () -> Void
    var longPressLabel: String?
    var onLongPress: (() -> Void)?
    /// Told where the button sits on screen (window coordinates).
    var onFrameChange: ((CGRect) -> Void)?
}

@MainActor
class URLRouter: ObservableObject {
    @Published var inputText: String = ""
    @Published var inputMode: InputMode = .empty
    @Published var previewURL: URL?
    @Published var pageTitle: String?
    @Published var actionResult: ActionResult?
    @Published var isMinimized: Bool = false
    @Published var showHistory: Bool = false
    /// Bumped to ask ContentView to refocus the input field (cursor goes to end).
    @Published var focusInputToken: Int = 0

    /// True while the page on screen came over plain http, where anything
    /// typed into it travels unencrypted. Set when a page commits, so a
    /// tracking link that forwards to https never shows the warning.
    @Published var pageIsInsecure = false

    /// Drives the loading mark. Between Go and the first bytes of a page the
    /// screen used to stay blank, for seconds on a slow connection, which
    /// read as "nothing happens".
    @Published var pageLoad: PageLoad = .idle

    weak var webView: WKWebView?
    /// A window the page opened (sign-in popups); shown until it closes.
    @Published var popup: WebPopup?
    /// Where the Share button sits, so the share popover points at it on
    /// regular width (iPad, the open iPhone Duo) instead of at the middle of
    /// the screen, which on the open Duo is the fold.
    var shareSourceRect: CGRect?

    private var cancellables = Set<AnyCancellable>()
    private var cachedSettings: Settings = Settings.load()

    /// Shared process pool for WKWebView — pre-warms the WebContent process
    static let sharedProcessPool: WKProcessPool = {
        let pool = WKProcessPool()
        // Pre-warm by creating a throwaway web view
        let config = WKWebViewConfiguration()
        config.processPool = pool
        let _ = WKWebView(frame: .zero, configuration: config)
        return pool
    }()

    struct ActionResult: Identifiable {
        let id = UUID()
        let message: String
        let isError: Bool
    }

    /// Call after saving settings to pick up changes
    func reloadSettings() {
        cachedSettings = Settings.load()
    }

    private func showToast(_ message: String, isError: Bool) {
        actionResult = ActionResult(message: message, isError: isError)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            if self?.actionResult?.message == message {
                self?.actionResult = nil
            }
        }
    }

    var availableActions: [RouteAction] {
        let settings = cachedSettings

        switch inputMode {
        case .empty:
            return [RouteAction(id: "history", label: "History", icon: "clock.arrow.circlepath", perform: { self.showHistory = true })]
        case .text:
            var actions: [RouteAction] = []
            if settings.isEnabled("search") {
                actions.append(RouteAction(id: "search", label: "Search", icon: "magnifyingglass", perform: searchGoogle))
            }
            if settings.isEnabled("obsidian") {
                actions.append(RouteAction(id: "obsidian", label: "Note", icon: "note.text", perform: { self.saveTextToObsidian() }))
            }
            if settings.isEnabled("obsidianTask") {
                actions.append(RouteAction(id: "obsidianTask", label: "Task", icon: "checkmark.square", perform: { self.saveTextToObsidian(asTask: true) }))
            }
            if settings.isEnabled("share") {
                actions.append(makeShareAction())
            }
            if settings.isEnabled("copy") {
                actions.append(RouteAction(id: "copy", label: "Copy", icon: "doc.on.doc", perform: copyContent))
            }
            actions.append(RouteAction(id: "history", label: "History", icon: "clock.arrow.circlepath", perform: { self.showHistory = true }))
            return actions
        case .url:
            var actions: [RouteAction] = []
            if settings.isEnabled("safari") {
                actions.append(RouteAction(id: "safari", label: "Safari", icon: "safari", perform: openInSafari))
            }
            if settings.isEnabled("shelfRead") {
                actions.append(RouteAction(id: "shelfRead", label: "ShelfRead", icon: "book.closed", perform: sendToShelfRead))
            }
            if settings.isEnabled("obsidian") {
                actions.append(RouteAction(id: "obsidian", label: "Note", icon: "note.text", perform: { self.saveToObsidian() }))
            }
            if settings.isEnabled("obsidianTask") {
                actions.append(RouteAction(id: "obsidianTask", label: "Task", icon: "checkmark.square", perform: { self.saveToObsidian(asTask: true) }))
            }
            if settings.isEnabled("kurato") {
                actions.append(RouteAction(id: "kurato", label: "Kurato", icon: "tray.and.arrow.down", perform: sendToKurato))
            }
            if settings.isEnabled("share") {
                actions.append(makeShareAction())
            }
            if settings.isEnabled("copy") {
                actions.append(RouteAction(id: "copy", label: "Copy", icon: "doc.on.doc", perform: copyContent))
            }
            actions.append(RouteAction(id: "history", label: "History", icon: "clock.arrow.circlepath", perform: { self.showHistory = true }))
            return actions
        }
    }

    /// The panel's "Not secure" label and the dot on the minimized bubble.
    var showsNotSecure: Bool {
        fieldShowsPage && pageIsInsecure
    }

    private func makeShareAction() -> RouteAction {
        var action = RouteAction(id: "share", label: "Share", icon: "square.and.arrow.up", perform: { self.shareContent() })
        action.onFrameChange = { [weak self] frame in self?.shareSourceRect = frame }
        return action
    }

    init() {
        $inputText
            .debounce(for: .milliseconds(150), scheduler: RunLoop.main)
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.detectInputMode()
            }
            .store(in: &cancellables)
    }

    // MARK: - Input Detection

    /// Typing only changes which actions are offered. It never opens a page
    /// and never touches the page that is open: builds 57 to 60 loaded every
    /// half-typed address and then wrote the loaded page's address back into
    /// the field, under the cursor.
    private func detectInputMode() {
        inputMode = InputMode.classify(inputText)
    }

    // MARK: - The page and the field

    /// The address the URL actions act on: what the field says. That is the
    /// page on screen unless the user has typed another address and not
    /// pressed Go yet.
    private var actionURL: URL? {
        if case .url(let url) = inputMode { return url }
        return nil
    }

    /// True while the field shows the page on screen, so the page's title,
    /// its HTML and its "Not secure" state belong to the address in the field.
    var fieldShowsPage: Bool {
        actionURL != nil && actionURL == previewURL
    }

    private var actionPageTitle: String? { fieldShowsPage ? pageTitle : nil }
    private var actionWebView: WKWebView? { fieldShowsPage ? webView : nil }

    /// Opens `url` as the page on screen.
    private func open(_ url: URL) {
        inputText = url.absoluteString
        inputMode = .url(url)
        if previewURL != url {
            showPage(url)
            pageTitle = nil
            pageIsInsecure = false
        }
        actionResult = nil
    }

    /// Puts `url` on screen. With no page up yet the loading mark starts at
    /// once, before the web view exists; otherwise the web view reports the
    /// start itself (`pageStartedLoading`).
    private func showPage(_ url: URL) {
        if previewURL == nil { pageLoad = .first }
        previewURL = url
    }

    /// The web view began to fetch a page. `showingPage` is false while it
    /// has nothing on screen yet.
    func pageStartedLoading(showingPage: Bool) {
        pageLoad = showingPage ? .next : .first
    }

    /// The new page started to show, or the load ended without one.
    func pageStoppedLoading() {
        pageLoad = .idle
    }

    /// The web view moved to another address (a link tap, a redirect). The
    /// field follows, unless the user is typing in it.
    func pageDidNavigate(to newURL: URL, isEditing: Bool) {
        if previewURL != newURL {
            HistoryStore.add(HistoryEntry(
                id: UUID(),
                url: newURL.absoluteString,
                title: pageTitle,
                text: nil,
                action: "visit",
                timestamp: Date()
            ))
        }
        previewURL = newURL
        guard !isEditing else { return }
        inputText = newURL.absoluteString
        inputMode = .url(newURL)
    }

    // MARK: - Deep Link Handling

    func handleURL(_ url: URL) {
        if url.scheme?.lowercased() == "snaproute",
           url.host == "open",
           let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let urlParam = components.queryItems?.first(where: { $0.name == "url" })?.value,
           let realURL = URL(string: urlParam) {
            inputText = realURL.absoluteString
            showPage(realURL)
            inputMode = .url(realURL)
            pageTitle = nil
            actionResult = nil
            isMinimized = false
            return
        }

        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return
        }
        inputText = url.absoluteString
        showPage(url)
        inputMode = .url(url)
        pageTitle = nil
        actionResult = nil
        isMinimized = false
    }

    /// Pre-fill the input field from a history entry without performing its
    /// action. An address opens its page; text just waits in the field.
    func recallToInput(_ text: String) {
        actionResult = nil
        isMinimized = false
        inputText = text
        detectInputMode()
        if case .url(let url) = inputMode { open(url) }
        focusInputToken &+= 1
    }

    // MARK: - Submit (Return key)

    /// The keyboard's Go key on the wrapping address field. iOS 27 doesn't
    /// call `onSubmit` for a field that can wrap; the key types a line break
    /// instead. Returns the text without it when `new` is `old` plus exactly
    /// one line break, which is what the key produces. Pasted text with line
    /// breaks in it (a note) differs by more than that and is left alone.
    nonisolated static func textBeforeGoKey(old: String, new: String) -> String? {
        guard new.count == old.count + 1 else { return nil }
        for index in new.indices where new[index] == "\n" {
            var candidate = new
            candidate.remove(at: index)
            if candidate == old { return old }
        }
        return nil
    }

    /// Go: opens a typed address, searches for anything else.
    func handleSubmit() {
        // The debounce may not have seen the last keystrokes yet.
        detectInputMode()
        switch inputMode {
        case .empty: break
        case .text: searchGoogle()
        case .url(let url): open(url)
        }
    }

    // MARK: - Popups

    func showPopup(_ webView: WKWebView) {
        popup = WebPopup(webView: webView)
    }

    /// Closes the popup; with a web view, only if that is the one showing
    /// (a page may close a window that was already dismissed).
    func closePopup(_ webView: WKWebView? = nil) {
        guard let current = popup else { return }
        if let webView, current.webView !== webView { return }
        popup = nil
    }

    // MARK: - Minimize / Expand

    func toggleMinimize() {
        isMinimized.toggle()
    }

    /// The X in iPhone Duo's side bar: drops the current page or text and
    /// opens the panel (if it isn't already) with the cursor in the empty
    /// field, one tap instead of bubble, clear, tap the field.
    func startNewEntry() {
        clearInput()
        isMinimized = false
        focusInputToken &+= 1
    }

    // MARK: - Actions

    func clearInput() {
        inputText = ""
        inputMode = .empty
        previewURL = nil
        pageTitle = nil
        pageIsInsecure = false
        pageLoad = .idle
        // Note: actionResult intentionally preserved — toast self-dismisses after 2.5s
    }

    func openInSafari() {
        guard let url = actionURL else { return }
        recordHistory(action: "safari")
        guard let safari = Self.safariURL(for: url) else {
            UIApplication.shared.open(url)
            return
        }
        UIApplication.shared.open(safari) { opened in
            if !opened { UIApplication.shared.open(url) }
        }
    }

    /// A plain web link goes to the default browser, which can be Emberleap
    /// itself, so "Open in Safari" would just come back here. The
    /// x-safari-http(s) schemes always mean Safari (iOS 17+, undocumented,
    /// hence the fallback to the plain link above).
    nonisolated static func safariURL(for url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.scheme = "x-safari-" + scheme
        return components.url
    }

    func searchGoogle() {
        guard case .text(let query) = inputMode else { return }
        recordHistory(action: "search")
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        guard let url = URL(string: "https://www.google.com/search?q=\(encoded)") else { return }
        showPage(url)
        inputMode = .url(url)
        inputText = url.absoluteString
        pageTitle = nil
        actionResult = nil
        isMinimized = true
    }

    func sendToShelfRead() {
        guard let url = actionURL else { return }

        let settings = cachedSettings
        let ingestURL = settings.shelfReadIngestURL
        guard !ingestURL.isEmpty else {
            showToast("ShelfRead URL not configured", isError: true)
            return
        }

        guard let baseComponents = URLComponents(string: ingestURL) else {
            showToast("Invalid ShelfRead URL", isError: true)
            return
        }

        // Extract HTML directly from the WebView (real browser-rendered content)
        if let webView = actionWebView {
            webView.evaluateJavaScript("document.documentElement.outerHTML") { [weak self] result, error in
                if let html = result as? String, html.count >= 100 {
                    self?.postToShelfRead(baseComponents: baseComponents, url: url, html: html)
                } else {
                    // WebView extraction failed — fall back to /ingest-url
                    self?.postToShelfRead(baseComponents: baseComponents, url: url, html: nil)
                }
            }
        } else {
            // No WebView available — fall back to /ingest-url
            postToShelfRead(baseComponents: baseComponents, url: url, html: nil)
        }
    }

    private func postToShelfRead(baseComponents: URLComponents, url: URL, html: String?) {
        var components = baseComponents
        var payload: [String: String] = ["url": url.absoluteString]

        if let html {
            components.path = "/ingest-article"
            payload["html"] = html
        } else {
            components.path = "/ingest-url"
        }

        guard let endpoint = components.url else {
            showToast("Invalid ShelfRead URL", isError: true)
            return
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        URLSession.shared.dataTask(with: request) { [weak self] _, response, error in
            DispatchQueue.main.async {
                if error != nil {
                    self?.showToast("Failed to send", isError: true)
                } else if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 {
                    self?.recordHistory(action: "shelfRead")
                    self?.showToast("Sent to ShelfRead", isError: false)
                } else {
                    self?.showToast("ShelfRead error", isError: true)
                }
            }
        }.resume()
    }

    func saveToObsidian(asTask: Bool = false) {
        guard let url = actionURL else { return }
        let actionType = asTask ? "obsidianTask" : "obsidian"
        recordHistory(action: actionType)
        let settings = cachedSettings
        let title = actionPageTitle ?? Self.titleFromURL(url)
        let time = Self.timeFormatter.string(from: Date())

        // Try direct file access first
        if settings.obsidianUseDirectAccess && ObsidianVaultManager.shared.hasVaultAccess {
            if settings.obsidianDailyNote {
                let prefix = asTask ? "- [ ] " : "- "
                let stamp = asTask ? " ➕ \(Self.creationStampFormatter.string(from: Date()))" : ""
                let line = asTask ? "\(prefix)[\(title)](\(url.absoluteString))\(stamp)" : "\(prefix)\(time) [\(title)](\(url.absoluteString))"
                if ObsidianVaultManager.shared.appendToDailyNote(content: line, dailyNoteFolder: settings.obsidianFolder) {
                    showToast(asTask ? "Saved task" : "Saved note", isError: false)
                    logToObsidianHistory(action: asTask ? "task" : "note", title: title, url: url.absoluteString)
                    clearInput()
                } else {
                    showToast("Failed to save", isError: true)
                }
            } else {
                let taskLine = asTask ? "- [ ] [\(title)](\(url.absoluteString))\n\n" : ""
                let fullContent = "\(taskLine)# \(title)\n\nSource: [\(url.absoluteString)](\(url.absoluteString))\n\nSaved from Emberleap on \(Self.dateFormatter.string(from: Date()))"
                if ObsidianVaultManager.shared.saveNote(title: title, content: fullContent, folder: settings.obsidianFolder) {
                    showToast(asTask ? "Saved task" : "Saved note", isError: false)
                    logToObsidianHistory(action: asTask ? "task" : "note", title: title, url: url.absoluteString)
                    clearInput()
                } else {
                    showToast("Failed to save", isError: true)
                }
            }
            return
        }

        // Fallback to URI scheme
        if settings.obsidianDailyNote {
            let content = asTask ? "- [ ] [\(title)](\(url.absoluteString)) ➕ \(Self.creationStampFormatter.string(from: Date()))" : "- \(time) [\(title)](\(url.absoluteString))"
            appendToDailyNote(content: content, settings: settings)
            logToObsidianHistory(action: asTask ? "task" : "note", title: title, url: url.absoluteString)
            clearInput()
        } else {
            let fullContent = "# \(title)\n\nSource: [\(url.absoluteString)](\(url.absoluteString))\n\nSaved from Emberleap on \(Self.dateFormatter.string(from: Date()))"
            openObsidianNote(title: title, content: fullContent, settings: settings)
            logToObsidianHistory(action: asTask ? "task" : "note", title: title, url: url.absoluteString)
            clearInput()
        }
    }

    func saveTextToObsidian(asTask: Bool = false) {
        guard case .text(let text) = inputMode else { return }
        let actionType = asTask ? "obsidianTask" : "obsidian"
        recordHistory(action: actionType)
        let settings = cachedSettings

        // Try direct file access first
        if settings.obsidianUseDirectAccess && ObsidianVaultManager.shared.hasVaultAccess {
            if settings.obsidianDailyNote {
                let time = Self.timeFormatter.string(from: Date())
                let prefix = asTask ? "- [ ] " : "- "
                let line = asTask ? "\(prefix)\(text) ➕ \(Self.creationStampFormatter.string(from: Date()))" : "\(prefix)\(time) \(text)"
                if ObsidianVaultManager.shared.appendToDailyNote(content: line, dailyNoteFolder: settings.obsidianFolder) {
                    showToast(asTask ? "Saved task" : "Saved note", isError: false)
                    logToObsidianHistory(action: asTask ? "task" : "note", title: text, url: nil)
                    clearInput()
                } else {
                    showToast("Failed to save", isError: true)
                }
            } else {
                let title = String(text.prefix(50)).replacingOccurrences(of: "\n", with: " ")
                let taskLine = asTask ? "- [ ] \(text)\n\n" : ""
                let content = "\(taskLine)\(text)"
                if ObsidianVaultManager.shared.saveNote(title: title, content: content, folder: settings.obsidianFolder) {
                    showToast(asTask ? "Saved task" : "Saved note", isError: false)
                    logToObsidianHistory(action: asTask ? "task" : "note", title: text, url: nil)
                    clearInput()
                } else {
                    showToast("Failed to save", isError: true)
                }
            }
            return
        }

        // Fallback to URI scheme
        if settings.obsidianDailyNote {
            let time = Self.timeFormatter.string(from: Date())
            let content = asTask ? "- [ ] \(text) ➕ \(Self.creationStampFormatter.string(from: Date()))" : "- \(time) \(text)"
            appendToDailyNote(content: content, settings: settings)
            logToObsidianHistory(action: asTask ? "task" : "note", title: text, url: nil)
            clearInput()
        } else {
            let title = String(text.prefix(50)).replacingOccurrences(of: "\n", with: " ")
            openObsidianNote(title: title, content: text, settings: settings)
            logToObsidianHistory(action: asTask ? "task" : "note", title: text, url: nil)
            clearInput()
        }
    }

    func copyContent() {
        recordHistory(action: "copy")
        switch inputMode {
        case .url(let url):
            UIPasteboard.general.url = url
            showToast("Link copied", isError: false)
        case .text(let text):
            UIPasteboard.general.string = text
            showToast("Copied", isError: false)
        case .empty:
            break
        }
    }

    func shareContent() {
        var items: [Any] = []
        switch inputMode {
        case .url(let url):
            items = [url]
        case .text(let text):
            items = [text]
        case .empty:
            return
        }
        let activityVC = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let rootVC = windowScene.windows.first?.rootViewController {
            // Find the topmost presented controller
            var topVC = rootVC
            while let presented = topVC.presentedViewController { topVC = presented }
            let fallbackRect = CGRect(x: topVC.view.bounds.midX, y: topVC.view.bounds.maxY - 100, width: 0, height: 0)
            activityVC.popoverPresentationController?.sourceView = topVC.view
            activityVC.popoverPresentationController?.sourceRect = shareSourceRect.map { topVC.view.convert($0, from: nil) } ?? fallbackRect
            topVC.present(activityVC, animated: true)
        }
    }

    // MARK: - Kurato

    func sendToKurato() {
        guard let url = actionURL else { return }

        let settings = cachedSettings
        let ingestURL = settings.kuratoIngestURL
        let apiKey = settings.kuratoApiKey

        guard !ingestURL.isEmpty else {
            showToast("Kurato URL not configured", isError: true)
            return
        }
        guard !apiKey.isEmpty else {
            showToast("Kurato API key not configured", isError: true)
            return
        }

        // Extract HTML from WebView, then POST
        let title = actionPageTitle
        if let webView = actionWebView {
            webView.evaluateJavaScript("document.documentElement.outerHTML") { [weak self] result, error in
                let html = result as? String
                self?.postToKurato(ingestURL: ingestURL, apiKey: apiKey, url: url, title: title, html: html)
            }
        } else {
            postToKurato(ingestURL: ingestURL, apiKey: apiKey, url: url, title: title, html: nil)
        }
    }

    private func postToKurato(ingestURL: String, apiKey: String, url: URL, title: String?, html: String?) {
        guard let endpoint = URL(string: ingestURL) else {
            showToast("Invalid Kurato URL", isError: true)
            return
        }

        var payload: [String: String] = ["url": url.absoluteString]
        if let html { payload["html"] = html }
        if let title { payload["title"] = title }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                if error != nil {
                    self?.showToast("Failed to send", isError: true)
                    return
                }
                guard let httpResponse = response as? HTTPURLResponse else {
                    self?.showToast("Kurato error", isError: true)
                    return
                }
                if httpResponse.statusCode == 200 {
                    // Try to parse projectName from response
                    var toastMsg = "Sent to Kurato"
                    if let data,
                       let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let projectName = json["projectName"] as? String {
                        toastMsg = "Sent to \(projectName)"
                    }
                    self?.recordHistory(action: "kurato")
                    self?.showToast(toastMsg, isError: false)
                    self?.logToObsidianHistory(action: "kurato", title: title ?? Self.titleFromURL(url), url: url.absoluteString)
                } else if httpResponse.statusCode == 401 {
                    self?.showToast("Invalid API key", isError: true)
                } else {
                    self?.showToast("Kurato error (\(httpResponse.statusCode))", isError: true)
                }
            }
        }.resume()
    }

    // MARK: - Obsidian History (background, best-effort)

    private func logToObsidianHistory(action: String, title: String, url: String?) {
        let settings = cachedSettings
        guard settings.isEnabled("obsidianHistory"),
              settings.obsidianUseDirectAccess,
              ObsidianVaultManager.shared.hasVaultAccess else { return }

        // Skip actions whose primary path already wrote a line to the daily note —
        // logging here would duplicate the entry the user just saw appear.
        if settings.obsidianDailyNote, action == "note" || action == "task" {
            return
        }

        let folder = settings.obsidianFolder
        let time = Self.timeFormatter.string(from: Date())
        let linkPart: String
        if let url {
            linkPart = "[\(title)](\(url))"
        } else {
            linkPart = title
        }
        let line = "- \(time) **\(action)**: \(linkPart)"

        // Fire-and-forget on background queue — must not slow down the app
        DispatchQueue.global(qos: .utility).async {
            _ = ObsidianVaultManager.shared.appendToDailyNote(content: line, dailyNoteFolder: folder)
        }
    }

    // MARK: - Obsidian Helpers

    private func appendToDailyNote(content: String, settings: Settings) {
        // Use Advanced URI plugin: obsidian://adv-uri?vault=X&daily=true&data=Y&mode=append
        var components = URLComponents()
        components.scheme = "obsidian"
        components.host = "adv-uri"
        components.queryItems = [
            URLQueryItem(name: "daily", value: "true"),
            URLQueryItem(name: "data", value: content),
            URLQueryItem(name: "mode", value: "append"),
        ]
        if !settings.obsidianVault.isEmpty {
            components.queryItems?.append(URLQueryItem(name: "vault", value: settings.obsidianVault))
        }

        if let url = components.url {
            UIApplication.shared.open(url) { [weak self] success in
                DispatchQueue.main.async {
                    if success {
                        self?.showToast("Added to daily note", isError: false)
                    } else {
                        self?.showToast("Obsidian or Advanced URI not installed", isError: true)
                    }
                }
            }
        }
    }

    private func openObsidianNote(title: String, content: String, settings: Settings) {
        var components = URLComponents()
        components.scheme = "obsidian"
        components.host = "new"
        components.queryItems = [
            URLQueryItem(name: "name", value: title),
            URLQueryItem(name: "content", value: content),
        ]
        if !settings.obsidianVault.isEmpty {
            components.queryItems?.append(URLQueryItem(name: "vault", value: settings.obsidianVault))
        }
        if !settings.obsidianFolder.isEmpty {
            components.queryItems?.append(URLQueryItem(name: "path", value: "\(settings.obsidianFolder)/\(title)"))
        }

        if let obsidianURL = components.url {
            UIApplication.shared.open(obsidianURL) { [weak self] success in
                if !success {
                    DispatchQueue.main.async {
                        self?.showToast("Obsidian not installed", isError: true)
                    }
                }
            }
        }
    }

    private func recordHistory(action: String) {
        let entry = HistoryEntry(
            id: UUID(),
            url: actionURL?.absoluteString,
            title: actionPageTitle,
            text: inputMode == .text(inputText.trimmingCharacters(in: .whitespacesAndNewlines)) ? inputText.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
            action: action,
            timestamp: Date()
        )
        HistoryStore.add(entry)
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    /// Obsidian Tasks creation-date format, appended to the end of a task line: "➕ 2026-06-07 14:30"
    private static let creationStampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    /// Extract a readable title from a URL when page title isn't available.
    /// e.g. "https://example.com/blog/my-post" → "my-post — example.com"
    static func titleFromURL(_ url: URL) -> String {
        let host = url.host ?? "Untitled"
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if path.isEmpty { return host }
        let lastSegment = path.components(separatedBy: "/").last ?? path
        let cleaned = lastSegment
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
        return "\(cleaned) — \(host)"
    }
}
