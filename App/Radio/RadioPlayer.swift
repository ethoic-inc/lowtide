import AVFoundation
import LowtideKit
import MediaPlayer
import Network
import Observation
import UIKit

/// Plays a live radio stream through AVPlayer.
///
/// Separate from `AudioPlayer` on purpose: that one downloads whole files and
/// schedules them gaplessly, which a never-ending stream can't do. The two hand
/// off: starting one stops the other (`AppModel` wires the hooks).
///
/// - Reads the station's ICY / timed metadata and shows the current song in the
///   app, on the Lock Screen and in CarPlay, as a live stream (no scrubber).
/// - Reconnects by itself when the stream drops or the network comes back.
@Observable
final class RadioPlayer {
    private(set) var station: RadioStation?
    private(set) var nowPlaying: StreamTitle?
    private(set) var isPlaying = false
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    /// A station is loaded (playing, paused, or reconnecting).
    var isActive: Bool { station != nil }

    /// Called right before a station starts, so the music queue can stop.
    @ObservationIgnored var willStart: () -> Void = {}
    /// Counts a play with the directory (Radio Browser asks for this).
    @ObservationIgnored var countClick: (String) -> Void = { _ in }
    @ObservationIgnored weak var artwork: RadioArtwork?

    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var item: AVPlayerItem?
    @ObservationIgnored private var metadataOutput: AVPlayerItemMetadataOutput?
    @ObservationIgnored private let metadataReader = MetadataReader()
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var itemObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var reconnect: Task<Void, Never>?
    @ObservationIgnored private var titlePoll: Task<Void, Never>?
    @ObservationIgnored private var attempts = 0
    @ObservationIgnored private let pathMonitor = NWPathMonitor()
    @ObservationIgnored private var generation = 0
    /// Which of the station's addresses (https first) is in use.
    @ObservationIgnored private var candidate = 0
    @ObservationIgnored private var candidateWorked = false
    /// The https address refused TLS or the connection: the host really is http-only.
    @ObservationIgnored private var secureRefused = false
    private static let retry = RetryPolicy(firstDelay: .seconds(1), maxDelay: .seconds(30))
    /// How often to ask an ICY station what's on. Each ask reads about 16 KB.
    private static let titleInterval: Duration = .seconds(20)
    private static let userAgent: String = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        return "Lowtide/\(version)"
    }()

    init() {
        player.automaticallyWaitsToMinimizeStalling = true
        metadataReader.onTitle = { [weak self] raw in self?.received(raw) }
        observations.append(player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            let status = player.timeControlStatus
            Task { @MainActor in self?.timeControlChanged(status) }
        })
        observeNetwork()
    }

    // MARK: Transport

    func play(_ station: RadioStation) {
        willStart()
        self.station = station
        nowPlaying = nil
        attempts = 0
        candidate = 0
        candidateWorked = false
        secureRefused = false
        connect()
        if let uuid = station.uuid { countClick(uuid) }
    }

    func togglePlayPause() { isPlaying || isLoading ? pause() : resume() }

    /// Live radio has no "where you left off": resuming joins the stream live.
    func resume() {
        guard station != nil else { return }
        willStart()
        attempts = 0
        connect()
    }

    func pause() {
        generation += 1
        reconnect?.cancel()
        titlePoll?.cancel()
        player.pause()
        player.replaceCurrentItem(with: nil)
        tearDownItem()
        isPlaying = false
        isLoading = false
        updateNowPlaying()
    }

    func stop() {
        guard station != nil else { return }
        pause()
        station = nil
        nowPlaying = nil
        errorMessage = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: Connecting

    private func connect() {
        guard let station else { return }
        generation += 1
        let gen = generation
        reconnect?.cancel()
        tearDownItem()
        errorMessage = nil
        isLoading = true
        isPlaying = false

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, policy: .longFormAudio)
        try? session.setActive(true)

        let urls = station.streamCandidates
        let item = AVPlayerItem(asset: AVURLAsset(url: urls[min(candidate, urls.count - 1)]))
        // Keep a short buffer: this is live, and long buffers mean old songs on screen.
        item.preferredForwardBufferDuration = 8
        let output = AVPlayerItemMetadataOutput(identifiers: nil)
        output.setDelegate(metadataReader, queue: metadataReader.queue)
        item.add(output)
        self.item = item
        metadataOutput = output

        observations.append(item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            let blocked = Self.isInsecureBlock(item.error)
            let refused = Self.isConnectionRefused(item.error)
            Task { @MainActor in self?.dropped(gen, insecureBlocked: blocked, refused: refused) }
        })
        let center = NotificationCenter.default
        for name in [AVPlayerItem.failedToPlayToEndTimeNotification, AVPlayerItem.didPlayToEndTimeNotification] {
            // A live stream that "ends" has dropped.
            itemObservers.append(center.addObserver(forName: name, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.dropped(gen) }
            })
        }
        player.replaceCurrentItem(with: item)
        player.play()
        updateNowPlaying()
        loadArtwork()
    }

    private func tearDownItem() {
        titlePoll?.cancel()
        titlePoll = nil
        observations.removeSubrange(1...) // keep the player's own observation
        itemObservers.forEach(NotificationCenter.default.removeObserver)
        itemObservers = []
        if let item, let metadataOutput { item.remove(metadataOutput) }
        item = nil
        metadataOutput = nil
    }

    private func timeControlChanged(_ status: AVPlayer.TimeControlStatus) {
        guard item != nil else { return }
        switch status {
        case .playing:
            isPlaying = true
            isLoading = false
            attempts = 0
            candidateWorked = true
            errorMessage = nil
            if titlePoll == nil { pollTitles() }
        case .waitingToPlayAtSpecifiedRate:
            isLoading = true
        case .paused:
            break
        @unknown default:
            break
        }
        updateNowPlaying()
    }

    /// The stream failed or ended. Try again with a growing wait (1, 2, 4… 30 s).
    private func dropped(_ gen: Int, insecureBlocked: Bool = false, refused: Bool = false) {
        guard gen == generation, let station else { return }
        let urls = station.streamCandidates
        // The https address didn't work: try the station's own address now.
        if !candidateWorked, candidate < urls.count - 1 {
            if urls.count > 1 && candidate == 0 { secureRefused = refused }
            candidate += 1
            connect()
            return
        }
        if insecureBlocked && !candidateWorked {
            if secureRefused {
                // Retrying can't help: the host has no https and iOS won't open plain http.
                pause()
                errorMessage = "This station only streams over plain http, which iOS blocks."
                updateNowPlaying()
                return
            }
            // https answered but didn't play (busy, say): keep retrying https.
            candidate = 0
        }
        attempts += 1
        isPlaying = false
        isLoading = true
        errorMessage = attempts > 3 ? "\(station.name) isn't answering. Still trying…" : "Reconnecting…"
        updateNowPlaying()
        let wait = Self.retry.delay(beforeRetry: attempts)
        reconnect?.cancel()
        reconnect = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled, let self, gen == self.generation else { return }
            self.connect()
        }
    }

    /// The signal came back while reconnecting: try now instead of waiting out the timer.
    private func observeNetwork() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in
                guard let self, self.station != nil, self.isLoading, self.reconnect != nil else { return }
                self.connect()
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "com.ethoic.lowtide.radio-network"))
    }

    // MARK: Metadata

    /// AVPlayer doesn't pass on Shoutcast/Icecast titles, so ask the station
    /// directly every so often. Stops for good if the station sends none.
    private func pollTitles() {
        guard let station, !station.isHLS else { return }
        let urls = station.streamCandidates
        let url = urls[min(candidate, urls.count - 1)]
        let gen = generation
        titlePoll = Task { [weak self] in
            // Stop only when the station answers without titles three times running;
            // a failed check (timeout, network blip) just waits for the next one.
            var misses = 0
            while !Task.isCancelled, misses < 3 {
                let raw: String??
                do { raw = try await IcyMetadata.fetchTitle(from: url, userAgent: Self.userAgent) } catch { raw = .none }
                guard !Task.isCancelled, let self, gen == self.generation else { return }
                switch raw {
                case .some(.some(let text)): misses = 0; self.received(text)
                case .some(.none): misses += 1
                case .none: break
                }
                try? await Task.sleep(for: Self.titleInterval)
            }
        }
    }

    private func received(_ raw: String) {
        let title = StreamTitle(icy: raw)
        // Some stations repeat their own name as the "song"; that's not news.
        if let title, title.artist == nil, title.title.caseInsensitiveCompare(station?.name ?? "") == .orderedSame { return }
        guard title != nowPlaying else { return }
        nowPlaying = title
        updateNowPlaying()
    }

    // MARK: Lock Screen, Control Center, CarPlay

    private func loadArtwork() {
        guard let station, let artwork else { return }
        Task {
            guard await artwork.image(for: station) != nil, self.station == station else { return }
            updateNowPlaying()
        }
    }

    func updateNowPlaying() {
        guard let station else { return }
        var info: [String: Any] = [
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if let song = nowPlaying {
            info[MPMediaItemPropertyTitle] = song.title
            info[MPMediaItemPropertyArtist] = [song.artist, station.name].compactMap { $0 }.joined(separator: " · ")
        } else {
            info[MPMediaItemPropertyTitle] = station.name
            info[MPMediaItemPropertyArtist] = errorMessage ?? station.tagLine ?? "Live Radio"
        }
        info[MPMediaItemPropertyAlbumTitle] = station.name
        if let image = artwork?.cached(station) {
            info[MPMediaItemPropertyArtwork] = Self.nowPlayingArtwork(image)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        let commands = MPRemoteCommandCenter.shared()
        // Nothing to skip or scrub on a live stream.
        for command in [commands.nextTrackCommand, commands.previousTrackCommand, commands.changePlaybackPositionCommand] {
            command.isEnabled = false
        }
    }

    /// Music took over: give the queue its controls back.
    static func restoreMusicCommands() {
        let commands = MPRemoteCommandCenter.shared()
        for command in [commands.nextTrackCommand, commands.previousTrackCommand, commands.changePlaybackPositionCommand] {
            command.isEnabled = true
        }
    }

    /// ATS refused a plain-http address (NSURLErrorAppTransportSecurityRequiresSecureConnection).
    nonisolated private static func isInsecureBlock(_ error: Error?) -> Bool {
        var current = error as NSError?
        while let error = current {
            if error.code == NSURLErrorAppTransportSecurityRequiresSecureConnection { return true }
            current = error.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }

    /// The address couldn't be reached over TLS at all (no https server, bad certificate).
    nonisolated private static func isConnectionRefused(_ error: Error?) -> Bool {
        let refusals: Set<Int> = [
            NSURLErrorCannotConnectToHost, NSURLErrorCannotFindHost, NSURLErrorSecureConnectionFailed,
            NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasBadDate,
            NSURLErrorServerCertificateNotYetValid, NSURLErrorServerCertificateHasUnknownRoot,
            NSURLErrorTimedOut,
        ]
        var current = error as NSError?
        while let error = current {
            if error.domain == NSURLErrorDomain, refusals.contains(error.code) { return true }
            current = error.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }

    nonisolated private static func nowPlayingArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
    }
}

/// Receives timed metadata on its own queue and hands the stream title to the main actor.
private final class MetadataReader: NSObject, AVPlayerItemMetadataOutputPushDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "com.ethoic.lowtide.radio-metadata")
    /// Set once at start-up, before any metadata arrives.
    nonisolated(unsafe) var onTitle: @MainActor (String) -> Void = { _ in }

    nonisolated func metadataOutput(
        _ output: AVPlayerItemMetadataOutput,
        didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
        from track: AVPlayerItemTrack?
    ) {
        let items = groups.flatMap(\.items)
        // ICY streams send `icy/StreamTitle`; HLS streams use common title/artist keys.
        // AVMetadataItem is immutable once delivered; it only crosses to the loading task.
        nonisolated(unsafe) let icy = items.first { $0.identifier == AVMetadataIdentifier("icy/StreamTitle") }
        nonisolated(unsafe) let title = items.first { $0.commonKey == .commonKeyTitle }
        nonisolated(unsafe) let artist = items.first { $0.commonKey == .commonKeyArtist }
        let handler = onTitle
        Task {
            var text: String?
            if let icy {
                text = try? await icy.load(.stringValue)
            } else if let title, let name = try? await title.load(.stringValue) {
                let by = try? await artist?.load(.stringValue)
                text = by.map { "\($0) - \(name)" } ?? name
            }
            guard let text else { return }
            await MainActor.run { handler(text) }
        }
    }
}
