import AetherEngine
import SwiftUI

/// Words for what the original file is, and for what the TV gets from it.
@MainActor
struct StreamInfo {
    let engine: AetherEngine
    let item: MediaItem?
    let source: SourceProbe?
    let usesSimplerStream: Bool

    /// "MKV · 4K · HEVC · Dolby Vision", read from the file itself and not from its name where possible.
    var original: String {
        [fileType, resolution, codec(source?.videoCodecName), range].compactMap { $0 }.joined(separator: " · ")
    }

    var picture: String {
        if engine.airPlayPictureStaysLocal { return "Not sent, only the sound is" }
        if let encoded = engine.videoTranscode {
            let size = Self.resolutionName(width: encoded.width, height: encoded.height)
            return "Re-encoded on this phone to \(size) \(codec(encoded.codec.rawValue) ?? ""), about \(encoded.bitRate / 1_000_000) Mbps"
        }
        if usesSimplerStream, engine.sourceVideoFormat == .dolbyVision { return "Original quality, without Dolby Vision" }
        return "Original quality, not re-encoded"
    }

    var sound: String? {
        let track = engine.audioTracks.first { $0.id == engine.activeAudioTrackIndex }
        let name = track.flatMap { codec($0.codec) }
        switch engine.audioDelivery {
        case .streamCopy: return name.map { "\($0), original quality" } ?? "Original quality"
        case .bridged, .decoded: return name.map { "Converted from \($0)" } ?? "Converted"
        case .noAudioInSource: return "None in this file"
        case .droppedNoPipeline: return "Could not be converted"
        default: return nil
        }
    }

    private var fileType: String? {
        let byName = item.flatMap { MediaKind.fileExtension(in: $0.url) }
        guard let container = source?.containerFormat?.lowercased() else { return byName == "m3u8" ? "HLS stream" : byName?.uppercased() }
        // FFmpeg reads each family with one reader, so the name decides within a family.
        if container.contains("matroska") { return byName == "webm" ? "WebM" : "MKV" }
        if container.contains("mp4") { return byName == "mov" ? "MOV" : "MP4" }
        if container.contains("hls") { return "HLS stream" }
        if container.contains("dash") { return "DASH stream" }
        if container.contains("mpegts") { return "MPEG-TS" }
        if container.contains("asf") { return "WMV" }
        return container.split(separator: ",").first?.uppercased()
    }

    private var resolution: String? {
        guard let source, source.videoWidth > 0, source.videoHeight > 0 else { return nil }
        return Self.resolutionName(width: Int(source.videoWidth), height: Int(source.videoHeight))
    }

    /// Films are often cropped, so 3840 × 1600 is still 4K.
    private static func resolutionName(width: Int, height: Int) -> String {
        if width >= 3400 || height >= 2000 { return "4K" }
        if width >= 2400 || height >= 1400 { return "1440p" }
        if width >= 1800 || height >= 1000 { return "1080p" }
        if width >= 1200 || height >= 700 { return "720p" }
        return "\(height)p"
    }

    private var range: String? {
        guard source != nil else { return nil }
        switch engine.sourceVideoFormat {
        case .sdr: return nil
        case .hdr10: return "HDR10"
        case .hdr10Plus: return "HDR10+"
        case .dolbyVision: return "Dolby Vision"
        case .hlg: return "HLG"
        }
    }

    private func codec(_ name: String?) -> String? {
        guard let name = name?.lowercased(), !name.isEmpty else { return nil }
        let names = ["h264": "H.264", "hevc": "HEVC", "av1": "AV1", "vp9": "VP9", "vp8": "VP8", "mpeg2video": "MPEG-2",
                     "mpeg4": "MPEG-4", "vc1": "VC-1", "aac": "AAC", "ac3": "Dolby Digital", "eac3": "Dolby Digital Plus",
                     "truehd": "Dolby TrueHD", "dts": "DTS", "dca": "DTS", "flac": "FLAC", "opus": "Opus", "mp3": "MP3", "vorbis": "Vorbis"]
        return names[name] ?? name.uppercased()
    }
}

/// The table on the casting screen.
struct StreamInfoTable: View {
    let info: StreamInfo

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 8) {
            row("Original file", info.original)
            row("Picture on TV", info.picture)
            if let sound = info.sound { row("Sound on TV", sound) }
        }
        .font(.footnote)
        .padding(14)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value)
        }
    }
}
