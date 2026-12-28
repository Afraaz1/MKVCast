import AetherEngine
import AVFoundation
import Combine
import MediaPlayer
import UIKit

/// Plays one video at a time. AetherEngine repackages it on the phone, without re-encoding the picture
/// where the TV can take it, and serves it over Wi-Fi to the TV that AirPlay hands it to.
@MainActor
final class Player: ObservableObject {
    let engine: AetherEngine

    @Published private(set) var item: MediaItem?
    @Published private(set) var isCasting = false
    /// What the engine read from the file when it opened it.
    @Published private(set) var source: SourceProbe?
    @Published private(set) var failure: String?
    @Published private(set) var usesSimplerStream = false
    @Published private(set) var subtitleTrack: Int?

    /// "Simpler stream" from the player's menu, kept for a TV that always needs it.
    @Published var prefersSimplerStream = UserDefaults.standard.bool(forKey: "simplerStream") {
        didSet { UserDefaults.standard.set(prefersSimplerStream, forKey: "simplerStream") }
    }

    private var loading: Task<Void, Never>?
    private var openedFile: URL?
    private var observers: Set<AnyCancellable> = []
    private var lastLogged = -10.0
    private var lastTime = 0.0
    private var isOpening = false

    init() {
        EngineLog.handler = { DiagnosticLog.shared.add($0) }
        do { engine = try AetherEngine() } catch { fatalError("The video engine did not start: \(error)") }
        engine.nativeAudioSessionActivationEnabled = true
        engine.ownsVideoNowPlayingSession = true
        engine.ownsVideoNowPlayingCommands = true
        engine.ownsSoftwareNowPlaying = true
        // AirPlay does not say whether the receiver has a screen. This app is for TVs, so assume it has.
        engine.setAirPlayReceiverShowsVideo(true)

        engine.$currentAVPlayer
            .map { player -> AnyPublisher<Bool, Never> in
                player?.publisher(for: \.isExternalPlaybackActive).eraseToAnyPublisher() ?? Just(false).eraseToAnyPublisher()
            }
            .switchToLatest()
            // The flag drops for a moment whenever the stream is swapped for one the TV can reach.
            .debounce(for: .seconds(1), scheduler: DispatchQueue.main)
            .removeDuplicates()
            .sink { [weak self] in self?.castingChanged($0) }
            .store(in: &observers)

        engine.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.stateChanged($0) }
            .store(in: &observers)

        engine.clock.$currentTime
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.timeChanged($0) }
            .store(in: &observers)
    }

    // MARK: Opening

    func open(_ item: MediaItem) {
        close()
        self.item = item
        source = nil
        usesSimplerStream = prefersSimplerStream
        subtitleTrack = nil
        lastTime = 0
        if item.url.isFileURL, item.url.startAccessingSecurityScopedResource() { openedFile = item.url }
        log("open \(item.fileType) from \(item.source.rawValue)")
        engine.setNowPlayingInfo([MPMediaItemPropertyTitle: item.title])
        load(at: savedPosition(for: item))
    }

    func close() {
        rememberPosition()
        loading?.cancel()
        loading = nil
        if item != nil { engine.stop() }
        openedFile?.stopAccessingSecurityScopedResource()
        openedFile = nil
        item = nil
        failure = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func retry() { load(at: lastTime) }

    /// A video that has ended has to be opened again to replay.
    func togglePlay() {
        if engine.state == .ended { load(at: nil) } else { engine.togglePlayPause() }
    }

    func setSimplerStream(_ on: Bool) {
        prefersSimplerStream = on
        guard usesSimplerStream != on else { return }
        usesSimplerStream = on
        load(at: lastTime)
    }

    private func load(at position: Double?) {
        guard let item else { return }
        let position = position.flatMap { $0 > 1 ? $0 : nil }
        failure = nil
        isOpening = true
        lastLogged = -10
        var options = LoadOptions(httpHeaders: item.headers)
        // Formats no TV takes over AirPlay (VP9, MPEG-2, older AVI) are re-encoded on the phone.
        options.transcodesVideoForAirPlayReceiver = true
        if usesSimplerStream {
            // For TVs that turn down the full stream. LG sets have refused Dolby Vision ones.
            options.dolbyVisionHandling = .baseLayerOnly
        } else {
            options.prepareNativeSubtitles = true
        }
        log("load simpler=\(usesSimplerStream) at=\(position ?? 0)")
        loading?.cancel()
        loading = Task { [weak self, engine] in
            do {
                let source = try await engine.load(url: item.url, startPosition: position, options: options)
                guard !Task.isCancelled else { return }
                self?.isOpening = false
                if let source { self?.source = source }
                self?.subtitleTrack = engine.activeSubtitleTrackIndex
                if self?.isCasting == true { self?.updateTVSubtitles() }
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                self?.isOpening = false
                self?.failed(with: error.localizedDescription)
            }
        }
    }

    // MARK: Following the engine

    private func castingChanged(_ casting: Bool) {
        guard casting != isCasting else { return }
        log("casting \(casting)")
        isCasting = casting
        updateTVSubtitles()
    }

    private func stateChanged(_ state: PlaybackState) {
        guard item != nil else { return }
        UIApplication.shared.isIdleTimerDisabled = state == .playing
        log("state \(state)")
        // While a video is still opening, its error arrives from the load itself.
        if case .error(let message) = state, !isOpening { failed(with: message) }
        if state == .ended { forgetPosition() }
    }

    private func failed(with message: String) {
        guard item != nil else { return }
        let refused = engine.errorInfo?.kind == .airPlayReceiverRefused
        log("failed kind=\(engine.errorInfo?.kind.rawValue ?? "none") \(message)")
        if refused, !usesSimplerStream {
            log("the TV refused the stream, trying the simpler one")
            usesSimplerStream = true
            load(at: lastTime)
            return
        }
        failure = refused
            ? "Your TV turned down this video. Screen Mirroring in Control Center still works: start it there, choose your TV, then press Try Again."
            : message
    }

    private func timeChanged(_ time: Double) {
        guard item != nil else { return }
        if time > 1 { lastTime = time }
        guard abs(time - lastLogged) >= 5 || (time > 1 && lastLogged < 1) else { return }
        lastLogged = time
        log("playing t=\(String(format: "%.1f", time)) route=\(engine.videoRoute.rawValue) casting=\(isCasting)")
        rememberPosition()
    }

    // MARK: Subtitles

    func selectSubtitle(_ id: Int?) {
        subtitleTrack = id
        if let id { engine.selectSubtitleTrack(index: id) } else { engine.clearSubtitle() }
        updateTVSubtitles()
    }

    /// On the phone this app draws the subtitles. The TV has to draw its own.
    private func updateTVSubtitles() {
        engine.setNativeSubtitleRendering(isCasting && subtitleTrack != nil)
    }

    // MARK: Picking up where you left off

    private static let positionsKey = "positions"

    /// Without the query, because many sites put a new token in the address each time.
    private func positionKey(_ item: MediaItem) -> String {
        "\(item.url.host() ?? "")\(item.url.path())|\(item.title)"
    }

    private var positions: [String: Double] {
        get { UserDefaults.standard.dictionary(forKey: Self.positionsKey) as? [String: Double] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: Self.positionsKey) }
    }

    private func savedPosition(for item: MediaItem) -> Double? { positions[positionKey(item)] }

    private func rememberPosition() {
        guard let item, engine.duration > 0 else { return }
        let time = engine.clock.currentTime
        // The start and the credits are not worth coming back to. A 0 from a TV that is still starting is no news.
        if time > engine.duration * 0.95 { return forgetPosition() }
        guard time > 30 else { return }
        var all = positions
        if all.count > 200, let any = all.keys.first(where: { $0 != positionKey(item) }) { all[any] = nil }
        all[positionKey(item)] = time
        positions = all
    }

    private func forgetPosition() {
        guard let item else { return }
        positions[positionKey(item)] = nil
    }

    private func log(_ text: String) { DiagnosticLog.shared.add("[app] \(text)") }
}
