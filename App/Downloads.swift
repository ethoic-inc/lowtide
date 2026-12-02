import AVFoundation
import LowtideKit
import Network
import Observation
import UIKit

/// "Keep Favorites on This iPhone": every hearted song, and every song on a
/// hearted album, saved as the original file so it plays with no signal.
/// Unhearting removes the file on the next sync.
@Observable
final class Downloads {
    enum Status: Equatable {
        case idle
        case checking
        case downloading(done: Int, total: Int)
        case waiting(String)
    }

    /// What's on the device, so favorites still show and play offline.
    struct Manifest: Codable {
        var albums: [Album] = []
        var songs: [Song] = []
        var files: [String: String] = [:] // song id → file name
    }

    var client: SubsonicClient?
    private(set) var keepFavorites: Bool
    var allowsCellular: Bool {
        didSet {
            UserDefaults.standard.set(allowsCellular, forKey: Keys.cellular)
            if allowsCellular { scheduleSync() }
        }
    }
    private(set) var status = Status.idle
    private(set) var manifest = Manifest()
    private(set) var bytesOnDevice: Int64 = 0
    private(set) var failedCount = 0

    @ObservationIgnored private let directory: URL
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var running = false
    @ObservationIgnored private var runAgain = false
    @ObservationIgnored private let monitor = NWPathMonitor()

    private enum Keys {
        static let keep = "keepFavoritesOnDevice"
        static let cellular = "downloadOverCellular"
    }

    init() {
        directory = URL.applicationSupportDirectory.appending(path: "Lowtide Downloads", directoryHint: .isDirectory)
        keepFavorites = UserDefaults.standard.bool(forKey: Keys.keep)
        allowsCellular = UserDefaults.standard.bool(forKey: Keys.cellular)
        prepareDirectory()
        if let data = try? Data(contentsOf: manifestURL),
           let saved = try? JSONDecoder().decode(Manifest.self, from: data) {
            manifest = saved
        }
        measure()
        // Picks up again when Wi-Fi comes back.
        monitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            let expensive = path.isExpensive
            Task { @MainActor in
                guard let self, case .waiting = self.status, self.allowsCellular || !expensive else { return }
                self.scheduleSync()
            }
        }
        monitor.start(queue: .global(qos: .utility))
    }

    // MARK: Reading

    /// The kept file for a song, if there is one.
    func file(for songID: String) -> URL? {
        guard let name = manifest.files[songID] else { return nil }
        let url = directory.appending(path: name)
        return FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) ? url : nil
    }

    func isKept(_ song: Song) -> Bool { manifest.files[song.id] != nil }

    /// A kept album with its songs, for when the server can't be reached.
    func album(id: String) -> Album? { manifest.albums.first { $0.id == id } }

    // MARK: Changing

    func setKeepFavorites(_ keep: Bool) {
        keepFavorites = keep
        UserDefaults.standard.set(keep, forKey: Keys.keep)
        if keep { scheduleSync() } else { removeAll() }
    }

    /// Signing out forgets this server's songs.
    func signOut() {
        client = nil
        setKeepFavorites(false)
    }

    /// Hearts settle for a moment before downloads start, so a run of taps
    /// costs one sync.
    func scheduleSync(after seconds: Double = 0) {
        guard keepFavorites else { return }
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await sync()
        }
    }

    private func removeAll() {
        pending?.cancel()
        try? FileManager.default.removeItem(at: directory)
        prepareDirectory()
        manifest = Manifest()
        status = .idle
        failedCount = 0
        measure()
    }

    // MARK: Sync

    private func sync() async {
        if running { runAgain = true; return }
        guard keepFavorites, let client else { return }
        running = true
        if case .downloading = status {} else { status = .checking }
        // shortcut: downloads continue only for the few minutes iOS allows after
        // leaving the app. Move to a background URLSession if large first syncs
        // need to finish with the app closed.
        let background = UIApplication.shared.beginBackgroundTask(withName: "Keep favorites")
        defer {
            running = false
            UIApplication.shared.endBackgroundTask(background)
            if runAgain { runAgain = false; scheduleSync() }
        }

        let starred: Starred
        do {
            starred = try await client.starred()
        } catch {
            status = waitingStatus(for: error) ?? .idle
            return
        }
        var albums: [Album] = []
        for album in starred.albums {
            albums.append((try? await client.album(id: album.id)) ?? manifest.albums.first { $0.id == album.id } ?? album)
        }
        let wanted = OfflinePlan.songs(favorites: starred.songs, albums: albums)

        for id in OfflinePlan.removals(onDevice: Set(manifest.files.keys), wanted: wanted) {
            if let name = manifest.files.removeValue(forKey: id) {
                try? FileManager.default.removeItem(at: directory.appending(path: name))
            }
        }
        manifest.albums = albums
        manifest.songs = starred.songs
        save()

        let missing = wanted.filter { file(for: $0.id) == nil }
        failedCount = 0
        for (index, song) in missing.enumerated() {
            guard keepFavorites, !Task.isCancelled else { break }
            status = .downloading(done: index, total: missing.count)
            do {
                let name = try await download(song, client: client)
                guard keepFavorites else {
                    try? FileManager.default.removeItem(at: directory.appending(path: name))
                    break
                }
                manifest.files[song.id] = name
                save()
                measure()
            } catch {
                if let waiting = waitingStatus(for: error) {
                    status = waiting
                    return
                }
                failedCount += 1
            }
        }
        status = .idle
        measure()
    }

    /// The original file; an MP3 from the server when the iPhone can't play the original.
    private func download(_ song: Song, client: SubsonicClient) async throws -> String {
        let original = "\(song.id).\(song.suffix ?? "audio")"
        try await fetch(client.downloadURL(songID: song.id), to: original)
        if (try? AVAudioFile(forReading: directory.appending(path: original))) != nil { return original }
        try? FileManager.default.removeItem(at: directory.appending(path: original))
        let converted = "\(song.id).mp3"
        try await fetch(client.streamURL(songID: song.id, transcodeTo: "mp3"), to: converted)
        return converted
    }

    private func fetch(_ url: URL, to name: String) async throws {
        var request = URLRequest(url: url)
        request.allowsExpensiveNetworkAccess = allowsCellular
        let (temp, response) = try await URLSession.shared.download(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw SubsonicError.http(http.statusCode)
        }
        let destination = directory.appending(path: name)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temp, to: destination)
    }

    private func waitingStatus(for error: Error) -> Status? {
        guard let error = error as? URLError else { return nil }
        if error.networkUnavailableReason != nil { return .waiting("Waiting for Wi-Fi") }
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost, .cannotFindHost:
            return .waiting("Waiting for a connection")
        default:
            return nil
        }
    }

    // MARK: Storage

    private var manifestURL: URL { directory.appending(path: "manifest.json") }

    private func prepareDirectory() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var url = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true // the server already has these
        try? url.setResourceValues(values)
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(manifest) else { return }
        try? data.write(to: manifestURL, options: .atomic)
    }

    private func measure() {
        bytesOnDevice = manifest.files.values.reduce(Int64(0)) { total, name in
            let size = try? directory.appending(path: name).resourceValues(forKeys: [.fileSizeKey]).fileSize
            return total + Int64(size ?? 0)
        }
    }
}
