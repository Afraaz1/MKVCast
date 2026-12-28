import SwiftUI
import UniformTypeIdentifiers
import WebKit

struct WebPage: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

struct BrowserView: View {
    @ObservedObject var browser: Browser
    let open: (MediaItem) -> Void
    @State private var sheet: Sheet?
    @State private var picksFile = false

    enum Sheet: Identifiable {
        case videos, tabs, bookmarks
        case share(URL)
        var id: String {
            switch self {
            case .videos: return "videos"
            case .tabs: return "tabs"
            case .bookmarks: return "bookmarks"
            case .share: return "share"
            }
        }
    }

    var body: some View {
        TabPage(browser: browser, tab: browser.current, sheet: $sheet, picksFile: $picksFile)
            .id(browser.current.id)
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .videos: VideoList(tab: browser.current, open: open)
                case .tabs: TabList(browser: browser)
                case .bookmarks: BookmarkList(browser: browser)
                case .share(let url): ShareSheet(url: url)
                }
            }
            .fileImporter(isPresented: $picksFile, allowedContentTypes: [.movie, UTType(importedAs: "org.matroska.mkv")]) { result in
                if case .success(let url) = result { open(MediaItem(url: url, title: url.lastPathComponent, source: .file)) }
            }
            .alert("Not a video", isPresented: Binding(get: { browser.notice != nil }, set: { if !$0 { browser.notice = nil } })) {
                Button("OK") {}
            } message: { Text(browser.notice ?? "") }
    }
}

private struct TabPage: View {
    @ObservedObject var browser: Browser
    @ObservedObject var tab: BrowserTab
    @Binding var sheet: BrowserView.Sheet?
    @Binding var picksFile: Bool
    @State private var address = ""
    @FocusState private var editsAddress: Bool

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                WebPage(webView: tab.webView)
                if let message = tab.errorMessage {
                    note("wifi.exclamationmark", "The page did not open", message) { Button("Try Again") { tab.reload() } }
                } else if tab.url == nil, !tab.isLoading {
                    startPage
                }
                if !tab.videos.isEmpty { videosButton }
            }
            Divider()
            bar
        }
        .background(Color(.systemBackground))
        .onChange(of: tab.videos.count) { _, count in
            // For the build's screenshots
            if count > 0, sheet == nil, UserDefaults.standard.bool(forKey: "showVideos") { sheet = .videos }
        }
        .onChange(of: editsAddress) { _, editing in address = editing ? (tab.url?.absoluteString ?? "") : "" }
    }

    private func note(_ symbol: String, _ title: String, _ text: String, @ViewBuilder actions: () -> some View) -> some View {
        ContentUnavailableView { Label(title, systemImage: symbol) } description: { Text(text) } actions: { actions() }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemBackground))
    }

    /// The site's name stands in the empty field, in the normal text colour so it does not look like a hint.
    private var addressPrompt: Text {
        guard let host = tab.url?.host(), !editsAddress else { return Text("Search or enter website") }
        return Text(host).foregroundStyle(Color.primary)
    }

    private var startPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("MKVCast").font(.largeTitle.bold())
                Text("Open a page with a video on it. When MKVCast finds the video, a button appears. Play it, then tap AirPlay to send it to your TV.")
                    .foregroundStyle(.secondary)
                Button { picksFile = true } label: { Label("Open a video from Files", systemImage: "folder") }
                if !browser.bookmarks.isEmpty {
                    Text("Bookmarks").font(.headline)
                    ForEach(browser.bookmarks) { bookmark in
                        Button { tab.load(bookmark.url) } label: {
                            VStack(alignment: .leading) {
                                Text(bookmark.title).lineLimit(1)
                                Text(bookmark.url.host() ?? "").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: 600, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemBackground))
    }

    private var videosButton: some View {
        Button { sheet = .videos } label: {
            Label(tab.videos.count == 1 ? "Play video" : "\(tab.videos.count) videos found", systemImage: "play.fill")
                .font(.headline).padding(.horizontal, 8).padding(.vertical, 4)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .shadow(radius: 8, y: 3)
        .padding(.bottom, 14)
    }

    private var bar: some View {
        VStack(spacing: 4) {
            HStack(spacing: 10) {
                HStack {
                    if !editsAddress, tab.url?.scheme == "https" { Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary) }
                    TextField("Address", text: $address, prompt: addressPrompt)
                        .keyboardType(.webSearch)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .focused($editsAddress)
                        .onSubmit { tab.open(address) }
                    if editsAddress, !address.isEmpty {
                        Button { address = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .accessibilityLabel("Clear")
                    } else if tab.isLoading {
                        Button { tab.webView.stopLoading() } label: { Image(systemName: "xmark") }.accessibilityLabel("Stop")
                    } else if tab.url != nil {
                        Button { tab.reload() } label: { Image(systemName: "arrow.clockwise") }.accessibilityLabel("Reload")
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 42)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .bottomLeading) {
                    if tab.isLoading {
                        GeometryReader { space in
                            Capsule().fill(.tint).frame(width: space.size.width * tab.progress, height: 2).frame(maxHeight: .infinity, alignment: .bottom)
                        }
                        .allowsHitTesting(false)
                    }
                }
                if editsAddress { Button("Cancel") { editsAddress = false } }
            }
            if !editsAddress {
                HStack {
                    button("chevron.backward", "Back") { tab.webView.goBack() }.disabled(!tab.canGoBack)
                    Spacer()
                    button("chevron.forward", "Forward") { tab.webView.goForward() }.disabled(!tab.canGoForward)
                    Spacer()
                    Menu {
                        Button(browser.isBookmarked(tab.url) ? "Remove bookmark" : "Add bookmark", systemImage: "star") { browser.toggleBookmark(for: tab) }
                            .disabled(tab.url == nil)
                        Button("Share page", systemImage: "square.and.arrow.up") { if let url = tab.url { sheet = .share(url) } }
                            .disabled(tab.url == nil)
                        Button("Open a video from Files", systemImage: "folder") { picksFile = true }
                    } label: { Image(systemName: "ellipsis.circle").frame(width: 44, height: 40) }
                        .accessibilityLabel("More")
                    Spacer()
                    button("book", "Bookmarks") { sheet = .bookmarks }
                    Spacer()
                    button("square.on.square", "Tabs") { sheet = .tabs }
                }
                .font(.title3)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private func button(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 44, height: 40) }.accessibilityLabel(label)
    }
}

private struct VideoList: View {
    @ObservedObject var tab: BrowserTab
    let open: (MediaItem) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(tab.videos) { video in
                Button {
                    dismiss()
                    Task { open(await tab.withHeaders(video)) }
                } label: {
                    HStack(spacing: 12) {
                        Text(video.fileType).font(.caption2.bold()).frame(width: 52, height: 30)
                            .background(.tint.opacity(0.18), in: RoundedRectangle(cornerRadius: 6))
                        VStack(alignment: .leading) {
                            Text(video.title).lineLimit(2)
                            Text("\(video.source.label) · \(video.url.host() ?? "")").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                .foregroundStyle(.primary)
            }
            .navigationTitle("Videos on this page")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct TabList: View {
    @ObservedObject var browser: Browser
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(browser.tabs) { tab in
                    Button { browser.current = tab; dismiss() } label: {
                        VStack(alignment: .leading) {
                            Text(tab.title.isEmpty ? (tab.url?.host() ?? "New tab") : tab.title)
                                .fontWeight(tab === browser.current ? .semibold : .regular).lineLimit(1)
                            Text(tab.url?.host() ?? "").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .foregroundStyle(.primary)
                }
                .onDelete { offsets in offsets.map { browser.tabs[$0] }.forEach(browser.close) }
            }
            .navigationTitle("Tabs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("New Tab", systemImage: "plus") { browser.newTab(); dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct BookmarkList: View {
    @ObservedObject var browser: Browser
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(browser.bookmarks) { bookmark in
                    Button(bookmark.title) { browser.current.load(bookmark.url); dismiss() }.foregroundStyle(.primary)
                }
                .onDelete { offsets in offsets.map { browser.bookmarks[$0] }.forEach(browser.removeBookmark) }
            }
            .overlay {
                if browser.bookmarks.isEmpty {
                    ContentUnavailableView("No bookmarks", systemImage: "book", description: Text("Add one from the ••• menu on a page."))
                }
            }
            .navigationTitle("Bookmarks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
