import AetherEngine
import SwiftUI

/// Draws the subtitles on the phone, over the picture.
struct SubtitleOverlay: View {
    @ObservedObject var engine: AetherEngine
    @ObservedObject var clock: PlaybackClock

    var body: some View {
        let now = clock.sourceTime
        let cues = engine.subtitleCues.filter { $0.startTime <= now && now < $0.endTime }
        GeometryReader { space in
            ZStack {
                ForEach(cues) { cue in
                    if case .image(let image) = cue.body {
                        let frame = frame(of: image, in: space.size)
                        Image(decorative: image.cgImage, scale: 1)
                            .resizable()
                            .frame(width: frame.width, height: frame.height)
                            .position(x: frame.midX, y: frame.midY)
                    }
                }
                VStack {
                    Spacer()
                    ForEach(cues) { cue in
                        if let text = cue.text {
                            Text(text)
                                .font(.system(size: max(16, min(space.size.width, space.size.height) * 0.05), weight: .semibold))
                                .multilineTextAlignment(.center)
                                .foregroundStyle(.white)
                                .shadow(color: .black, radius: 1, x: 1, y: 1)
                                .shadow(color: .black, radius: 3)
                        }
                    }
                }
                .padding(.bottom, max(12, (space.size.height - pictureSize(in: space.size).height) / 2 + 12))
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity)
            }
        }
        .allowsHitTesting(false)
    }

    private func pictureSize(in space: CGSize) -> CGSize {
        let video = engine.currentAVPlayerItem?.presentationSize ?? .zero
        let shape = video.width > 0 && video.height > 0 ? video : CGSize(width: 16, height: 9)
        let scale = min(space.width / shape.width, space.height / shape.height)
        return CGSize(width: shape.width * scale, height: shape.height * scale)
    }

    /// Picture subtitles are placed on the disc's canvas, which is as wide as the video and centred on it.
    private func frame(of image: SubtitleImage, in space: CGSize) -> CGRect {
        let picture = pictureSize(in: space)
        let canvas = image.canvasSize.width > 0 ? image.canvasSize : picture
        let size = CGSize(width: picture.width, height: picture.width * canvas.height / max(canvas.width, 1))
        return CGRect(x: (space.width - size.width) / 2 + image.position.minX * size.width,
                      y: (space.height - size.height) / 2 + image.position.minY * size.height,
                      width: image.position.width * size.width, height: image.position.height * size.height)
    }
}
