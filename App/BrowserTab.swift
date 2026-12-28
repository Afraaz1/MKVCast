import Combine
import UIKit
import WebKit

/// One browser tab. Loads pages with the same engine as Safari and collects the videos on them.
@MainActor
final class BrowserTab: NSObject, ObservableObject, Identifiable {
    let id = UUID()
    let webView: WKWebView

    @Published private(set) var url: URL?
    @Published private(set) var title = ""
    @Published private(set) var progress = 0.0
    @Published private(set) var isLoading = false
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var videos: [MediaItem] = []
    @Published var errorMessage: String?

    var onOpenVideo: ((MediaItem) -> Void)?
    var onNewTab: ((WKWebViewConfiguration) -> WKWebView?)?
    var onClose: (() -> Void)?
    var onNotice: ((String) -> Void)?

    /// The page being shown. A tab opened by a page starts with its opener's, for the Referer.
    private(set) var pageURL: URL?
    private var hasShownPage = false
    private var observers: Set<AnyCancellable> = []

    static func makeConfiguration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.preferences.isElementFullscreenEnabled = true
        // Without this, sites see an in-app browser and some of them hide their player.
        let version = UIDevice.current.systemVersion.split(separator: ".").prefix(2).joined(separator: ".")
        configuration.applicationNameForUserAgent = "Version/\(version) Mobile/15E148 Safari/604.1"
        return configuration
    }

    /// `configuration` comes from WebKit when a page opened this tab, and has to be used as it is.
    init(configuration: WKWebViewConfiguration? = nil, openedBy opener: BrowserTab? = nil) {
        pageURL = opener?.pageURL
        let configuration = configuration ?? Self.makeConfiguration()
        // A page's new tab arrives with its opener's controller. Each tab needs its own.
        let controller = WKUserContentController()
        configuration.userContentController = controller
        if let file = Bundle.main.url(forResource: "probe", withExtension: "js"),
           let script = try? String(contentsOf: file, encoding: .utf8) {
            controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart,
                                                  forMainFrameOnly: false, in: .defaultClient))
        }
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        controller.add(WeakMessageHandler(self), contentWorld: .defaultClient, name: "mkvcast")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.isInspectable = true

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pulledToRefresh), for: .valueChanged)
        webView.scrollView.refreshControl = refresh

        webView.publisher(for: \.url).receive(on: RunLoop.main).sink { [weak self] in self?.url = $0 }.store(in: &observers)
        webView.publisher(for: \.title).receive(on: RunLoop.main).sink { [weak self] in self?.title = $0 ?? "" }.store(in: &observers)
        webView.publisher(for: \.estimatedProgress).receive(on: RunLoop.main).sink { [weak self] in self?.progress = $0 }.store(in: &observers)
        webView.publisher(for: \.isLoading).receive(on: RunLoop.main).sink { [weak self] in self?.isLoading = $0 }.store(in: &observers)
        webView.publisher(for: \.canGoBack).receive(on: RunLoop.main).sink { [weak self] in self?.canGoBack = $0 }.store(in: &observers)
        webView.publisher(for: \.canGoForward).receive(on: RunLoop.main).sink { [weak self] in self?.canGoForward = $0 }.store(in: &observers)
    }

    @objc private func pulledToRefresh() {
        webView.reload()
        webView.scrollView.refreshControl?.endRefreshing()
    }

    func load(_ url: URL) {
        errorMessage = nil
        webView.load(URLRequest(url: url))
    }

    func reload() {
        errorMessage = nil
        if webView.url == nil, let url = pageURL { load(url) } else { webView.reload() }
    }

    /// Turns what was typed into an address, or into a web search.
    func open(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased() ?? "") { return load(url) }
        if !text.contains(" "), text.contains("."), let url = URL(string: "https://\(text)"), url.host() != nil { return load(url) }
        var search = URLComponents(string: "https://www.google.com/search")!
        search.queryItems = [URLQueryItem(name: "q", value: text)]
        if let url = search.url { load(url) }
    }

    private func add(_ item: MediaItem) {
        guard !videos.contains(where: { $0.id == item.id }), videos.count < 200 else { return }
        DiagnosticLog.shared.add("[browser] found \(item.fileType) (\(item.source.rawValue))")
        videos.append(item)
        videos.sort { $0.rank < $1.rank }
    }

    // MARK: What the video's server expects to see

    /// The video is fetched outside the web view, so it needs the cookies, page address and browser name
    /// the site would have got from the page.
    func withHeaders(_ item: MediaItem) async -> MediaItem {
        var item = item
        var headers: [String: String] = [:]
        if let agent = try? await webView.evaluateJavaScript("navigator.userAgent") as? String {
            headers["User-Agent"] = agent
        }
        if let page = pageURL, let host = page.host(), page.scheme == "https" || item.url.scheme == "http" {
            // The same rule browsers use: the whole address on the same site, only the site elsewhere.
            if host == item.url.host(), page.scheme == item.url.scheme {
                var clean = URLComponents(url: page, resolvingAgainstBaseURL: false)
                clean?.fragment = nil
                clean?.user = nil
                clean?.password = nil
                headers["Referer"] = clean?.string
            } else {
                headers["Referer"] = "\(page.scheme ?? "https")://\(host)\(page.port.map { ":\($0)" } ?? "")/"
            }
        }
        let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
            .filter { Self.matches($0, item.url) }
        if !cookies.isEmpty {
            headers["Cookie"] = cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
        }
        item.headers = headers
        return item
    }

    private static func matches(_ cookie: HTTPCookie, _ url: URL) -> Bool {
        guard let host = url.host()?.lowercased() else { return false }
        if cookie.isSecure, url.scheme != "https" { return false }
        if let expiry = cookie.expiresDate, expiry < Date() { return false }
        let domain = cookie.domain.lowercased()
        let hostMatches = domain.hasPrefix(".")
            ? host == domain.dropFirst() || host.hasSuffix(domain)
            : host == domain
        let path = url.path().isEmpty ? "/" : url.path()
        let base = cookie.path.hasSuffix("/") ? cookie.path : cookie.path + "/"
        return hostMatches && (path == cookie.path || path.hasPrefix(base))
    }

    private func openVideo(_ item: MediaItem) {
        add(item)
        Task {
            onOpenVideo?(await withHeaders(item))
            // The link opened a new tab only for the video, which would stay behind empty.
            if !hasShownPage, pageURL != nil { onClose?() }
        }
    }
}

/// The content controller keeps its handler alive, which would keep every closed tab alive too.
private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    private weak var tab: BrowserTab?
    init(_ tab: BrowserTab) { self.tab = tab }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        tab?.received(message.body)
    }
}

extension BrowserTab {
    fileprivate func received(_ body: Any) {
        guard let body = body as? [String: Any],
              let url = (body["url"] as? String).flatMap(URL.init(string:)),
              let source = (body["source"] as? String).flatMap(MediaItem.Source.init(rawValue:)) else { return }
        let text = body["title"] as? String ?? ""
        add(MediaItem(url: url, title: MediaKind.name(for: url, fallback: text.isEmpty ? title : text), source: source))
    }
}

extension BrowserTab: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let target = action.request.url, let scheme = target.scheme?.lowercased() else { return .cancel }
        if ["http", "https", "about", "blob", "data"].contains(scheme) { return .allow }
        if let video = MediaKind.videoURL(inPlayerLink: target) {
            openVideo(MediaItem(url: video, title: MediaKind.name(for: video, fallback: title), source: .link))
        } else if action.navigationType == .linkActivated {
            // Only on a tap: ads try to open other apps by themselves.
            _ = await UIApplication.shared.open(target)
        }
        return .cancel
    }

    /// Decided on the answer, not on the link: many sites have ordinary pages whose address ends in ".mkv".
    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        guard let target = response.response.url else { return .allow }
        let type = response.response.mimeType
        let isPage = type?.contains("html") ?? false
        let disposition = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")
        let isDownload = !response.canShowMIMEType || disposition?.lowercased().hasPrefix("attachment") == true
        let name = response.response.suggestedFilename ?? target.lastPathComponent
        let isVideo = !isPage && (MediaKind.isVideo(mimeType: type) || MediaKind.isVideo(fileName: name))

        if isVideo, response.isForMainFrame || isDownload {
            openVideo(MediaItem(url: target, title: MediaKind.isVideo(fileName: name) ? name : MediaKind.name(for: target, fallback: title),
                                source: .download))
            return .cancel
        }
        if isDownload {
            onNotice?("MKVCast only opens videos, so \"\(name)\" was not downloaded.")
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        pageURL = webView.url
        hasShownPage = true
        videos = []
        errorMessage = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        show(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        show(error)
    }

    private func show(_ error: Error) {
        let error = error as NSError
        // Stopped by the user, or stopped here because the link was a video.
        if error.code == NSURLErrorCancelled || (error.domain == "WebKitErrorDomain" && error.code == 102) { return }
        errorMessage = error.localizedDescription
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}

extension BrowserTab: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        onNewTab?(configuration)
    }

    func webViewDidClose(_ webView: WKWebView) { onClose?() }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {
        _ = await ask(message, frame: frame, cancel: false)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await ask(message, frame: frame, cancel: true)
    }

    private func ask(_ message: String, frame: WKFrameInfo, cancel: Bool) async -> Bool {
        guard var top = webView.window?.rootViewController else { return false }
        while let next = top.presentedViewController { top = next }
        if top is UIAlertController { return false }
        return await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: frame.securityOrigin.host, message: message, preferredStyle: .alert)
            if cancel { alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in continuation.resume(returning: false) }) }
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in continuation.resume(returning: true) })
            top.present(alert, animated: true)
        }
    }
}
