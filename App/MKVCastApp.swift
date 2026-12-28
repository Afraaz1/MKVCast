import SwiftUI

@main
struct MKVCastApp: App {
    @StateObject private var player = Player()
    @StateObject private var browser = Browser()

    var body: some Scene {
        WindowGroup {
            BrowserView(browser: browser) { player.open($0) }
                .fullScreenCover(isPresented: Binding(get: { player.item != nil }, set: { if !$0 { player.close() } })) {
                    PlayerView(player: player)
                }
                .onAppear(perform: start)
                .onOpenURL(perform: openURL)
        }
    }

    private func start() {
        browser.onOpenVideo = { player.open($0) }
        // The build's smoke test starts the app with -openPage or -playURL and reads the log.
        let settings = UserDefaults.standard
        if let page = settings.string(forKey: "openPage") { browser.current.open(page) }
        if let video = settings.string(forKey: "playURL").flatMap(URL.init(string:)) {
            player.open(MediaItem(url: video, title: MediaKind.name(for: video), source: .link))
        }
    }

    /// Files shared to the app, and mkvcast://open?url=… links, which only ever open the page or video in the browser.
    private func openURL(_ url: URL) {
        if url.isFileURL {
            player.open(MediaItem(url: url, title: url.lastPathComponent, source: .file))
        } else if let target = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "url" })?.value.flatMap(URL.init(string:)),
            ["http", "https"].contains(target.scheme?.lowercased() ?? "") {
            browser.current.load(target)
        }
    }
}
