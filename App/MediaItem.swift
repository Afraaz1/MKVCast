import Foundation

/// A video the browser found, or a file opened from the Files app.
struct MediaItem: Identifiable, Equatable {
    enum Source: String {
        case player, link, network, download, file

        var label: String {
            switch self {
            case .player: return "Playing on the page"
            case .link: return "Link on the page"
            case .network: return "Loaded by the page"
            case .download: return "Download"
            case .file: return "File"
            }
        }
    }

    let url: URL
    var title: String
    let source: Source
    var headers: [String: String] = [:]

    var id: String { url.absoluteString }

    var fileType: String { MediaKind.fileExtension(in: url)?.uppercased() ?? "VIDEO" }

    /// Best first: MKV is what the app is for, and a playlist beats the pieces around it.
    var rank: Int {
        let type = MediaKind.fileExtension(in: url) ?? ""
        let byType = ["mkv": 0, "mk3d": 0, "m3u8": 2, "mpd": 2][type] ?? 1
        return byType * 2 + (source == .link ? 1 : 0)
    }
}

enum MediaKind {
    static let extensions: Set<String> = [
        "mkv", "mk3d", "webm", "mp4", "m4v", "mov", "avi", "wmv", "flv", "m2ts", "m3u8", "mpd",
    ]

    static func isVideo(fileName: String) -> Bool {
        extensions.contains((fileName as NSString).pathExtension.lowercased())
    }

    static func isVideo(mimeType: String?) -> Bool {
        guard let type = mimeType?.lowercased() else { return false }
        return type.hasPrefix("video/")
            || ["application/x-matroska", "application/vnd.apple.mpegurl", "application/x-mpegurl",
                "application/dash+xml"].contains(type)
    }

    /// The video extension in the path, or else in a query value such as `?file=movie.mkv`.
    static func fileExtension(in url: URL) -> String? {
        let own = url.pathExtension.lowercased()
        if extensions.contains(own) { return own }
        let values = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.compactMap(\.value) ?? []
        return values.map { ($0 as NSString).pathExtension.lowercased() }.first(where: extensions.contains)
    }

    static func name(for url: URL, fallback: String = "") -> String {
        let last = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
        if isVideo(fileName: last) { return last }
        if !fallback.isEmpty { return fallback }
        return last.isEmpty || last == "/" ? (url.host() ?? "Video") : last
    }

    /// Sites with an "Open in VLC" or "Open in Infuse" button put the video's address in the link.
    static func videoURL(inPlayerLink link: URL) -> URL? {
        guard let scheme = link.scheme?.lowercased(),
              ["vlc", "vlc-x-callback", "infuse", "outplayer", "nplayer-http", "nplayer-https"].contains(scheme)
        else { return nil }
        if scheme.hasPrefix("nplayer-") {
            return URL(string: String(link.absoluteString.dropFirst("nplayer-".count)))
        }
        let items = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems
        if let value = items?.first(where: { $0.name == "url" })?.value, let url = webURL(value) { return url }
        guard let marker = link.absoluteString.range(of: "://") else { return nil }
        let rest = String(link.absoluteString[marker.upperBound...])
        return webURL(rest) ?? webURL(rest.removingPercentEncoding ?? "")
    }

    private static func webURL(_ text: String) -> URL? {
        // WebKit may drop the colon when an address sits where a host belongs: vlc://https//host/…
        let fixed = text.replacingOccurrences(of: #"^(https?):?//"#, with: "$1://", options: .regularExpression)
        guard let url = URL(string: fixed), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return url
    }
}
