import SwiftUI
import WebKit

struct Bookmark: Codable, Identifiable, Equatable {
    var title: String
    var url: URL
    var id: String { url.absoluteString }
}

/// The open tabs and the bookmarks.
@MainActor
final class Browser: ObservableObject {
    @Published private(set) var tabs: [BrowserTab] = []
    @Published var current: BrowserTab
    @Published var notice: String?
    @Published private(set) var bookmarks: [Bookmark] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(bookmarks), forKey: "bookmarks") }
    }

    var onOpenVideo: ((MediaItem) -> Void)?

    init() {
        bookmarks = UserDefaults.standard.data(forKey: "bookmarks")
            .flatMap { try? JSONDecoder().decode([Bookmark].self, from: $0) } ?? []
        let first = BrowserTab()
        current = first
        adopt(first)
    }

    private func adopt(_ tab: BrowserTab, after opener: BrowserTab? = nil) {
        tab.onOpenVideo = { [weak self] in self?.onOpenVideo?($0) }
        tab.onNotice = { [weak self] in self?.notice = $0 }
        tab.onClose = { [weak self, weak tab] in if let tab { self?.close(tab) } }
        tab.onNewTab = { [weak self, weak tab] configuration in
            guard let self else { return nil }
            let new = BrowserTab(configuration: configuration, openedBy: tab)
            self.adopt(new, after: tab)
            self.current = new
            return new.webView
        }
        let index = opener.flatMap { opener in tabs.firstIndex { $0 === opener } }.map { $0 + 1 } ?? tabs.count
        tabs.insert(tab, at: index)
    }

    func newTab() {
        let tab = BrowserTab()
        adopt(tab)
        current = tab
    }

    func close(_ tab: BrowserTab) {
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        tab.webView.stopLoading()
        tabs.remove(at: index)
        if tabs.isEmpty { return newTab() }
        if current === tab { current = tabs[max(0, index - 1)] }
    }

    func isBookmarked(_ url: URL?) -> Bool { bookmarks.contains { $0.url == url } }

    func toggleBookmark(for tab: BrowserTab) {
        guard let url = tab.url else { return }
        if isBookmarked(url) {
            bookmarks.removeAll { $0.url == url }
        } else {
            bookmarks.append(Bookmark(title: tab.title.isEmpty ? (url.host() ?? url.absoluteString) : tab.title, url: url))
        }
    }

    func removeBookmark(_ bookmark: Bookmark) { bookmarks.removeAll { $0 == bookmark } }
}
