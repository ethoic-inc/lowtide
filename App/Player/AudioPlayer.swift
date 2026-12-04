import AVFoundation
import LowtideKit
import MediaPlayer
import Network
import Observation
import UIKit

/// Plays the queue through AVAudioEngine, bit-for-bit where the hardware allows.
///
/// - Original files are downloaded whole (see `TrackCache`) and scheduled on one
///   player node, so the next track is queued sample-accurately behind the
///   current one: no gap between tracks of the same format.
/// - The session asks the hardware for the file's sample rate, so a 96 kHz FLAC
///   reaches a DAC that supports 96 kHz without resampling.
/// - Every stop or seek bumps `generation`; callbacks from older schedules are ignored.
/// - It keeps going on its own: downloads resume after a dropped connection,
///   playback picks up where it stopped when the signal returns, a song that
///   won't play is skipped, and the engine is rebuilt if iOS resets audio.
@Observable
final class AudioPlayer {
    var client: SubsonicClient?
    /// Songs kept on the device play from there, with or without a signal.
    @ObservationIgnored var localFile: (String) -> URL? = { _ in nil }
    @ObservationIgnored weak var artwork: ArtworkCache?
    // Radio hook: the live-stream player. Music starting stops it; remote play/pause goes to it while it's on.
    @ObservationIgnored weak var liveStream: RadioPlayer?

    private(set) var queue = PlayQueue()
    private(set) var isPlaying = false
    private(set) var isLoading = false
    private(set) var currentTime: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var errorMessage: String?
    /// Whether the device plays the current file at its own sample rate.
    private(set) var output: OutputMatch?

    var current: Song? { queue.current }

    @ObservationIgnored private var engine = AVAudioEngine()
    @ObservationIgnored private var node = AVAudioPlayerNode()
    @ObservationIgnored private let cache = TrackCache()
    @ObservationIgnored private var connectedFormat: AVAudioFormat?
    @ObservationIgnored private var currentFile: AVAudioFile?
    /// Player-time sample at which frame 0 of the current track sits.
    @ObservationIgnored private var base: AVAudioFramePosition = 0
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var prepared: (song: Song, file: AVAudioFile)?
    @ObservationIgnored private var preparing: Task<Void, Never>?
    @ObservationIgnored private var nextScheduled = false
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var engineObserver: NSObjectProtocol?
    @ObservationIgnored private let pathMonitor = NWPathMonitor()
    /// Playback stopped for lack of a signal; start again when it's back.
    @ObservationIgnored private var waitingForNetwork = false
    /// Songs in a row that wouldn't play; past a few, stop skipping.
    @ObservationIgnored private var failuresInARow = 0

    init() {
        engine.attach(node)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
        observeSession()
        observeEngine()
        observeNetwork()
        setUpRemoteCommands()
    }

    // MARK: Queue

    func play(_ songs: [Song], startAt index: Int = 0) {
        guard !songs.isEmpty else { return }
        queue = PlayQueue(songs: songs, startAt: index)
        start(at: 0)
    }

    func shuffle(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        queue = PlayQueue(songs: songs, startAt: Int.random(in: songs.indices))
        queue.setShuffle(true)
        start(at: 0)
    }

    func playNext(_ song: Song) {
        if queue.isEmpty { play([song]); return }
        queue.playNext(song)
        queueChanged()
    }

    func addToQueue(_ songs: [Song]) {
        if queue.isEmpty { play(songs); return }
        queue.append(songs)
        queueChanged()
    }

    func jump(to index: Int) {
        queue.jump(to: index)
        start(at: 0)
    }

    func setShuffle(_ on: Bool) {
        queue.setShuffle(on)
        queueChanged()
    }

    func cycleRepeat() {
        let all = PlayQueue.Repeat.allCases
        queue.repeatMode = all[(all.firstIndex(of: queue.repeatMode)! + 1) % all.count]
        queueChanged()
    }

    // MARK: Transport

    func togglePlayPause() { isPlaying ? pause() : resume() }

    func resume() {
        guard current != nil else { return }
        handOffFromRadio()
        guard currentFile != nil else { start(at: currentTime); return }
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            if !engine.isRunning { try engine.start() }
            node.play()
            isPlaying = true
            startTicker()
            updateNowPlaying()
        } catch {
            start(at: currentTime)
        }
    }

    func pause() {
        currentTime = renderedTime() ?? currentTime
        node.pause()
        engine.pause()
        isPlaying = false
        updateNowPlaying()
    }

    func next() {
        guard queue.skipForward() else { finishQueue(); return }
        start(at: 0)
    }

    func previous() {
        if currentTime > 3 || !queue.skipBack() {
            seek(to: 0)
        } else {
            start(at: 0)
        }
    }

    func seek(to seconds: TimeInterval) {
        guard let file = currentFile else { currentTime = seconds; return }
        schedule(file, from: seconds, thenPlay: isPlaying)
        updateNowPlaying()
    }

    func stop() {
        generation += 1
        preparing?.cancel()
        node.stop()
        engine.stop()
        ticker?.cancel()
        queue = PlayQueue()
        currentFile = nil
        prepared = nil
        nextScheduled = false
        isPlaying = false
        isLoading = false
        waitingForNetwork = false
        output = nil
        currentTime = 0
        duration = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: Loading

    /// Downloads (or finds) the current song and starts it at `seconds`.
    private func start(at seconds: TimeInterval) {
        handOffFromRadio()
        generation += 1
        let gen = generation
        node.stop()
        currentFile = nil
        prepared = nil
        preparing?.cancel()
        nextScheduled = false
        errorMessage = nil
        guard let song = current else { finishQueue(); return }
        currentTime = seconds
        duration = TimeInterval(song.duration ?? 0)
        isLoading = true
        isPlaying = true
        updateNowPlaying()

        Task {
            do {
                let file = try await open(song)
                guard gen == generation else { return }
                isLoading = false
                waitingForNetwork = false
                failuresInARow = 0
                duration = Double(file.length) / file.processingFormat.sampleRate
                schedule(file, from: seconds, thenPlay: true)
                updateNowPlaying()
                scrobble(song, submission: false)
                prepareNext()
            } catch {
                guard gen == generation, !(error is CancellationError) else { return }
                isLoading = false
                isPlaying = false
                if RetryPolicy.isRetryable(error) {
                    // No signal: hold this spot and start again when it's back.
                    waitingForNetwork = true
                    currentTime = seconds
                    errorMessage = "Waiting for a connection…"
                } else {
                    failuresInARow += 1
                    errorMessage = "Couldn't play \(song.title)."
                    if failuresInARow < 3, queue.skipForward() {
                        start(at: 0)
                        errorMessage = "Skipped \(song.title): it wouldn't play."
                        return
                    }
                }
                updateNowPlaying()
            }
        }
    }

    /// Formats iOS decodes itself. Anything else (DSD, APE, WavPack, Ogg) goes
    /// straight to a server conversion instead of downloading a file that can't play.
    static let decodableSuffixes: Set<String> = ["flac", "m4a", "alac", "mp4", "aac", "mp3", "wav", "aif", "aiff", "aifc", "caf"]

    /// The original file if the device can decode it, otherwise an MP3 the server makes.
    private func open(_ song: Song) async throws -> AVAudioFile {
        if let kept = localFile(song.id), let file = try? AVAudioFile(forReading: kept) { return file }
        guard let client else { throw SubsonicError.badResponse }
        if song.suffix.map({ Self.decodableSuffixes.contains($0.lowercased()) }) ?? true {
            // Two tries: a cached file that won't open is thrown away and fetched again.
            for _ in 0..<2 {
                let url = try await cache.file(for: song, client: client)
                if let file = try? AVAudioFile(forReading: url) { return file }
                await cache.discard(song)
            }
        }
        let converted = try await cache.file(for: song, client: client, transcoded: true)
        do {
            return try AVAudioFile(forReading: converted)
        } catch {
            await cache.discard(song, transcoded: true)
            throw error
        }
    }

    /// Fetches the next song ahead of time so it can follow with no gap.
    private func prepareNext() {
        preparing?.cancel()
        prepared = nil
        guard let next = queue.upNext else { return }
        let gen = generation
        preparing = Task {
            guard let file = try? await open(next), gen == generation, !Task.isCancelled else { return }
            prepared = (next, file)
            // Fetch the one after too, so a dropout mid-album has a cushion.
            if let client, let later = queue.upcoming(2).dropFirst().first, localFile(later.id) == nil {
                await cache.warm(later, client: client)
            }
        }
    }

    // MARK: Scheduling

    private func schedule(_ file: AVAudioFile, from seconds: TimeInterval, thenPlay: Bool) {
        generation += 1
        let gen = generation
        node.stop()
        nextScheduled = false
        do {
            try connect(file.processingFormat)
        } catch {
            errorMessage = "The audio device isn't available."
            isPlaying = false
            return
        }
        let rate = file.processingFormat.sampleRate
        let startFrame = min(AVAudioFramePosition(max(0, seconds) * rate), max(0, file.length - 1))
        let frames = AVAudioFrameCount(file.length - startFrame)
        node.scheduleSegment(file, startingFrame: startFrame, frameCount: frames, at: nil,
                             completionCallbackType: .dataPlayedBack, completionHandler: finishedHandler(gen))
        currentFile = file
        base = -startFrame
        currentTime = Double(startFrame) / rate
        if thenPlay {
            node.play()
            isPlaying = true
            startTicker()
        }
    }

    private func connect(_ format: AVAudioFormat) throws {
        let session = AVAudioSession.sharedInstance()
        if connectedFormat != format {
            engine.stop()
            try? session.setPreferredSampleRate(format.sampleRate)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            connectedFormat = format
        }
        if !engine.isRunning {
            try session.setActive(true)
            engine.prepare()
            try engine.start()
        }
        output = OutputMatch(fileRate: format.sampleRate, deviceRate: session.sampleRate)
    }

    /// Runs on an audio thread, so it must not be main-actor isolated; it hops back.
    private func finishedHandler(_ gen: Int) -> @Sendable (AVAudioPlayerNodeCompletionCallbackType) -> Void {
        Self.makeFinishedHandler(gen, player: self)
    }

    nonisolated private static func makeFinishedHandler(
        _ gen: Int, player: AudioPlayer
    ) -> @Sendable (AVAudioPlayerNodeCompletionCallbackType) -> Void {
        { [weak player] _ in
            Task { @MainActor in player?.trackFinished(gen) }
        }
    }

    /// Queues the prepared next song right behind the current one, sample-accurately,
    /// when both share a format. Different formats get a short gap instead.
    private func scheduleNextIfReady() {
        guard !nextScheduled, let prepared, let format = connectedFormat,
              prepared.song == queue.upNext,
              prepared.file.processingFormat == format,
              duration - currentTime < 10 else { return }
        node.scheduleFile(prepared.file, at: nil, completionCallbackType: .dataPlayedBack,
                          completionHandler: finishedHandler(generation))
        nextScheduled = true
    }

    private func trackFinished(_ gen: Int) {
        guard gen == generation, let finished = current else { return }
        scrobble(finished, submission: true)
        if nextScheduled, let prepared, let file = currentFile {
            queue.advanceAfterFinish()
            base += file.length
            currentFile = prepared.file
            duration = Double(prepared.file.length) / prepared.file.processingFormat.sampleRate
            nextScheduled = false
            currentTime = renderedTime() ?? 0
            updateNowPlaying()
            scrobble(prepared.song, submission: false)
            prepareNext()
        } else if queue.advanceAfterFinish() {
            start(at: 0)
        } else {
            finishQueue()
        }
    }

    /// The person changed what comes next. Undo an already-queued next song if it's now wrong.
    private func queueChanged() {
        if prepared?.song != queue.upNext {
            if nextScheduled, let file = currentFile {
                schedule(file, from: renderedTime() ?? currentTime, thenPlay: isPlaying)
            }
            prepareNext()
        }
        updateNowPlaying()
    }

    private func finishQueue() {
        generation += 1
        node.stop()
        isPlaying = false
        isLoading = false
        if let file = currentFile {
            schedule(file, from: 0, thenPlay: false)
        }
        currentTime = 0
        updateNowPlaying()
    }

    // MARK: Time

    private func renderedTime() -> TimeInterval? {
        guard let renderTime = node.lastRenderTime,
              let playerTime = node.playerTime(forNodeTime: renderTime) else { return nil }
        return max(0, Double(playerTime.sampleTime - base) / playerTime.sampleRate)
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.isPlaying else { return }
                if let time = self.renderedTime() {
                    self.currentTime = min(time, self.duration)
                }
                self.scheduleNextIfReady()
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    // MARK: Server

    private func scrobble(_ song: Song, submission: Bool) {
        guard let client else { return }
        Task.detached { try? await client.scrobble(songID: song.id, submission: submission) }
    }

    // MARK: Session

    private func observeSession() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            let options = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            MainActor.assumeIsolated {
                guard let self else { return }
                switch type {
                case .began:
                    if self.isPlaying { self.pause(); self.resumeAfterInterruption = true }
                case .ended:
                    if options.contains(.shouldResume), self.resumeAfterInterruption { self.resume() }
                    self.resumeAfterInterruption = false
                default: break
                }
            }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            MainActor.assumeIsolated {
                guard let self else { return }
                // Headphones unplugged: stop rather than play out loud.
                if reason == .oldDeviceUnavailable, self.isPlaying { self.pause() }
                // A new device (a USB DAC, AirPods): ask it for the file's rate again.
                if let format = self.connectedFormat {
                    let session = AVAudioSession.sharedInstance()
                    try? session.setPreferredSampleRate(format.sampleRate)
                    self.output = OutputMatch(fileRate: format.sampleRate, deviceRate: session.sampleRate)
                }
            }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuildEngine() }
        })
    }

    /// The output device changed (AirPlay, a DAC); the engine stopped itself.
    private func observeEngine() {
        if let engineObserver { NotificationCenter.default.removeObserver(engineObserver) }
        engineObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restartAfterDeviceChange() }
        }
    }

    private func restartAfterDeviceChange() {
        guard let file = currentFile else { return }
        connectedFormat = nil
        schedule(file, from: currentTime, thenPlay: isPlaying)
        updateNowPlaying()
    }

    /// iOS restarted its audio services (rare, but it kills every engine):
    /// build a fresh engine and carry on from the same spot.
    private func rebuildEngine() {
        let wasPlaying = isPlaying
        generation += 1
        engine = AVAudioEngine()
        node = AVAudioPlayerNode()
        engine.attach(node)
        connectedFormat = nil
        nextScheduled = false
        observeEngine()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
        if let file = currentFile {
            schedule(file, from: currentTime, thenPlay: wasPlaying)
            if !wasPlaying { isPlaying = false }
        } else if current != nil, wasPlaying {
            start(at: currentTime)
        }
        updateNowPlaying()
    }

    /// When the signal comes back, pick up the song that was waiting for it.
    private func observeNetwork() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in
                guard let self, self.waitingForNetwork, self.current != nil else { return }
                self.waitingForNetwork = false
                self.start(at: self.currentTime)
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "com.ethoic.lowtide.network"))
    }

    @ObservationIgnored private var resumeAfterInterruption = false

    // MARK: Lock screen, Control Center, CarPlay

    /// Radio hook: music is starting, so a playing station stops and gives back the controls.
    private func handOffFromRadio() {
        guard let radio = liveStream, radio.isActive else { return }
        radio.stop()
        RadioPlayer.restoreMusicCommands()
    }

    private func setUpRemoteCommands() {
        let commands = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ action: @escaping @MainActor (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus) {
            command.addTarget { event in
                nonisolated(unsafe) let event = event
                return MainActor.assumeIsolated { action(event) }
            }
        }
        // Radio hook: while a station is on, play/pause drive it and skips/seeks do nothing.
        on(commands.playCommand) { [weak self] _ in
            if let radio = self?.liveStream, radio.isActive { radio.resume() } else { self?.resume() }
            return .success
        }
        on(commands.pauseCommand) { [weak self] _ in
            if let radio = self?.liveStream, radio.isActive { radio.pause() } else { self?.pause() }
            return .success
        }
        on(commands.togglePlayPauseCommand) { [weak self] _ in
            if let radio = self?.liveStream, radio.isActive { radio.togglePlayPause() } else { self?.togglePlayPause() }
            return .success
        }
        on(commands.nextTrackCommand) { [weak self] _ in
            guard self?.liveStream?.isActive != true else { return .commandFailed }
            self?.next(); return .success
        }
        on(commands.previousTrackCommand) { [weak self] _ in
            guard self?.liveStream?.isActive != true else { return .commandFailed }
            self?.previous(); return .success
        }
        on(commands.changePlaybackPositionCommand) { [weak self] event in
            guard self?.liveStream?.isActive != true else { return .commandFailed }
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self?.seek(to: event.positionTime)
            return .success
        }
        on(commands.changeShuffleModeCommand) { [weak self] event in
            guard let event = event as? MPChangeShuffleModeCommandEvent else { return .commandFailed }
            self?.setShuffle(event.shuffleType != .off)
            return .success
        }
        on(commands.changeRepeatModeCommand) { [weak self] event in
            guard let self, let event = event as? MPChangeRepeatModeCommandEvent else { return .commandFailed }
            self.queue.repeatMode = switch event.repeatType {
            case .one: .one
            case .all: .all
            default: .off
            }
            self.queueChanged()
            return .success
        }
    }

    private func updateNowPlaying() {
        let commands = MPRemoteCommandCenter.shared()
        commands.changeShuffleModeCommand.currentShuffleType = queue.isShuffled ? .items : .off
        commands.changeRepeatModeCommand.currentRepeatType = switch queue.repeatMode {
        case .off: .off
        case .one: .one
        case .all: .all
        }
        guard let song = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying && !isLoading ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if let artist = song.artist { info[MPMediaItemPropertyArtist] = artist }
        if let album = song.album { info[MPMediaItemPropertyAlbumTitle] = album }
        if let image = artwork?.cached(song.coverArt, size: 600) {
            info[MPMediaItemPropertyArtwork] = Self.nowPlayingArtwork(image)
        } else if let artwork {
            let id = song.id
            Task {
                guard await artwork.image(song.coverArt, size: 600) != nil, current?.id == id else { return }
                updateNowPlaying()
            }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// Built outside the main actor: the system calls the handler on a background queue.
    nonisolated private static func nowPlayingArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
    }
}
