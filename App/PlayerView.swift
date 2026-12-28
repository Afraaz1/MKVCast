import AetherEngine
import AVKit
import SwiftUI

/// The system's AirPlay button.
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = true
        view.tintColor = .white
        view.activeTintColor = .systemBlue
        return view
    }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}

struct PlayerView: View {
    @ObservedObject var player: Player
    @ObservedObject var engine: AetherEngine
    @State private var showsControls = true
    @State private var hideTask: Task<Void, Never>?
    @State private var logFile: SharedFile?

    init(player: Player) {
        self.player = player
        engine = player.engine
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            AetherPlayerSurface(engine: engine).ignoresSafeArea()
            if isCasting {
                castingNote
            } else {
                SubtitleOverlay(engine: engine, clock: engine.clock).ignoresSafeArea()
            }
            Color.clear.contentShape(Rectangle()).ignoresSafeArea().onTapGesture { toggleControls() }
            if let failure = player.failure {
                failureNote(failure)
            } else if isWaiting {
                ProgressView().controlSize(.large).tint(.white)
            }
            if controlsVisible { controls.transition(.opacity) }
        }
        .foregroundStyle(.white)
        .statusBarHidden(!controlsVisible)
        .persistentSystemOverlays(controlsVisible ? .automatic : .hidden)
        .preferredColorScheme(.dark)
        .sheet(item: $logFile) { ShareSheet(url: $0.url) }
        .onAppear { scheduleHide() }
    }

    /// The build's screenshots show the casting screen without a TV.
    private var isCasting: Bool { player.isCasting || UserDefaults.standard.bool(forKey: "previewCasting") }

    private var info: StreamInfo { StreamInfo(engine: engine, item: player.item, source: player.source, usesSimplerStream: player.usesSimplerStream) }

    /// While casting the phone is the remote, so its buttons stay.
    private var controlsVisible: Bool { showsControls || isCasting || player.failure != nil || engine.playbackPhase == .ended }

    private var isWaiting: Bool {
        switch engine.playbackPhase {
        case .loading, .seeking, .rebuffering, .stalled: return true
        default: return false
        }
    }

    private var castingNote: some View {
        VStack(spacing: 12) {
            Image(systemName: "airplayvideo").font(.system(size: 54))
            Text("Playing on your TV").font(.headline)
            Text("Keep MKVCast running. The video goes through your phone.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            StreamInfoTable(info: info).padding(.top, 6)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 110)
        // On its side the phone has little room between the title and the buttons.
        .minimumScaleFactor(0.7)
    }

    private func failureNote(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle").font(.largeTitle)
            Text("This video could not be played").font(.headline)
            Text(message).font(.footnote).multilineTextAlignment(.center).foregroundStyle(.secondary)
            HStack {
                Button("Try Again") { player.retry() }.buttonStyle(.borderedProminent)
                Button("Share Log") { shareLog() }.buttonStyle(.bordered)
            }
        }
        .padding(24)
        .frame(maxWidth: 420)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
        .padding()
    }

    private var controls: some View {
        VStack {
            HStack(spacing: 18) {
                Button { player.close() } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                    .accessibilityLabel("Close")
                VStack(alignment: .leading, spacing: 2) {
                    Text(player.item?.title ?? "").font(.subheadline.weight(.semibold)).lineLimit(2)
                    Text(info.original).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                AirPlayButton().frame(width: 44, height: 44).accessibilityLabel("AirPlay")
                optionsMenu
            }
            Spacer()
            if player.failure == nil {
                if engine.airPlayPictureStaysLocal {
                    Text("Only the sound of this video can go to the TV. Use Screen Mirroring in Control Center for the picture.")
                        .font(.footnote).multilineTextAlignment(.center)
                }
                HStack(spacing: 44) {
                    Button { skip(-10) } label: { Image(systemName: "gobackward.10").font(.title) }.accessibilityLabel("Back 10 seconds")
                    Button { player.togglePlay(); scheduleHide() } label: {
                        Image(systemName: isPaused ? "play.fill" : "pause.fill").font(.system(size: 44)).frame(width: 60, height: 60)
                    }.accessibilityLabel(isPaused ? "Play" : "Pause")
                    Button { skip(10) } label: { Image(systemName: "goforward.10").font(.title) }.accessibilityLabel("Forward 10 seconds")
                }
                Scrubber(engine: engine, clock: engine.clock) { scheduleHide() }
            }
        }
        .padding()
        .background {
            LinearGradient(colors: [.black.opacity(0.7), .clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea().allowsHitTesting(false)
        }
    }

    private var isPaused: Bool {
        switch engine.playbackPhase {
        case .paused, .ended, .idle, .error: return true
        default: return false
        }
    }

    private var optionsMenu: some View {
        Menu {
            if !engine.subtitleTracks.isEmpty {
                Picker("Subtitles", selection: Binding(get: { player.subtitleTrack }, set: { player.selectSubtitle($0) })) {
                    Text("Off").tag(Int?.none)
                    ForEach(engine.subtitleTracks) { Text(label(for: $0)).tag(Int?.some($0.id)) }
                }
                .pickerStyle(.menu)
            }
            if engine.audioTracks.count > 1 {
                Picker("Audio", selection: Binding(get: { engine.activeAudioTrackIndex },
                                                   set: { if let id = $0 { engine.selectAudioTrack(index: id) } })) {
                    ForEach(engine.audioTracks) { Text(label(for: $0)).tag(Int?.some($0.id)) }
                }
                .pickerStyle(.menu)
            }
            Section {
                Toggle("Simpler stream (no Dolby Vision or TV subtitles)", isOn: Binding(get: { player.usesSimplerStream }, set: { player.setSimplerStream($0) }))
                Button("Share log", systemImage: "square.and.arrow.up") { shareLog() }
            }
        } label: {
            Image(systemName: "captions.bubble").frame(width: 44, height: 44)
        }
        .accessibilityLabel("Subtitles, audio and more")
    }

    private func label(for track: TrackInfo) -> String {
        let language = track.language.flatMap { Locale.current.localizedString(forLanguageCode: $0) }
        var parts = [language, track.name.isEmpty ? nil : track.name].compactMap { $0 }
        if parts.count == 2, parts[1].localizedCaseInsensitiveContains(parts[0]) { parts.removeFirst() }
        if parts.isEmpty { parts = ["Track \(track.id)"] }
        if track.channels > 2 { parts.append(track.channels == 8 ? "7.1" : track.channels == 6 ? "5.1" : "\(track.channels) ch") }
        if track.isForced { parts.append("forced") }
        return parts.joined(separator: " · ")
    }

    private func skip(_ seconds: Double) {
        scheduleHide()
        let end = engine.duration > 0 ? engine.duration - 1 : .infinity
        let target = max(0, min(engine.clock.currentTime + seconds, end))
        Task { await engine.seek(to: target) }
    }

    private func shareLog() { logFile = SharedFile(url: DiagnosticLog.shared.export()) }

    private func toggleControls() {
        withAnimation(.easeInOut(duration: 0.2)) { showsControls.toggle() }
        if showsControls { scheduleHide() }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, engine.playbackPhase == .playing, !UserDefaults.standard.bool(forKey: "keepControls") else { return }
            withAnimation { showsControls = false }
        }
    }
}

private struct Scrubber: View {
    @ObservedObject var engine: AetherEngine
    @ObservedObject var clock: PlaybackClock
    let onUse: () -> Void
    @State private var dragged: Double?

    var body: some View {
        let length = max(engine.duration, 1)
        let time = min(dragged ?? engine.seekTarget ?? clock.currentTime, length)
        VStack(spacing: 2) {
            Slider(value: Binding(get: { max(0, time) }, set: { dragged = $0; onUse() }), in: 0...length) { editing in
                guard !editing, let target = dragged else { return }
                Task {
                    await engine.seek(to: target)
                    dragged = nil
                }
            }
            .disabled(engine.duration <= 0)
            .accessibilityLabel("Position")
            HStack {
                Text(clockText(time))
                Spacer()
                Text(engine.duration > 0 ? "-" + clockText(length - time) : "")
            }
            .font(.caption.monospacedDigit())
        }
    }

    private func clockText(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "--:--" }
        let s = Int(max(0, seconds))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
