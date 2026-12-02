import Foundation
import LowtideKit

/// Downloads original files to Caches so the engine can schedule them back to
/// back with no gap.
/// shortcut: a track plays only once its whole file is downloaded; the next
/// track is prefetched so only the first has a wait. Upgrade to progressive
/// streaming (AVAudioConverter over a partial file) if start time on slow
/// networks becomes a complaint.
actor TrackCache {
    static let limitBytes = 4 * 1024 * 1024 * 1024 // 4 GB

    private let directory: URL
    private var downloads: [String: Task<URL, Error>] = [:]

    init() {
        directory = URL.cachesDirectory.appending(path: "Tracks", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Set `transcoded` to fetch an MP3 the server converts, for formats the
    /// device can't decode.
    func localFile(for song: Song, transcoded: Bool = false) -> URL {
        directory.appending(path: transcoded ? "\(song.id).mp3" : "\(song.id).\(song.suffix ?? "audio")")
    }

    func file(for song: Song, client: SubsonicClient, transcoded: Bool = false) async throws -> URL {
        let destination = localFile(for: song, transcoded: transcoded)
        let key = transcoded ? song.id + ".mp3" : song.id
        if FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: destination.path(percentEncoded: false))
            return destination
        }
        if let task = downloads[key] { return try await task.value }

        let url = client.streamURL(songID: song.id, transcodeTo: transcoded ? "mp3" : nil)
        let task = Task<URL, Error> {
            let (temp, response) = try await URLSession.shared.download(from: url)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw SubsonicError.http(http.statusCode)
            }
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temp, to: destination)
            return destination
        }
        downloads[key] = task
        defer { downloads[key] = nil }
        let file = try await task.value
        prune()
        return file
    }

    /// Removes the least recently played files once the cache passes its limit.
    func prune() {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys) else { return }
        let entries = files.compactMap { url -> (URL, Int, Date)? in
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            return (url, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }.sorted { $0.2 < $1.2 }
        var total = entries.reduce(0) { $0 + $1.1 }
        for (url, size, _) in entries where total > Self.limitBytes {
            try? FileManager.default.removeItem(at: url)
            total -= size
        }
    }
}
