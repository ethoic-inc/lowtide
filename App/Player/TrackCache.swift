import Foundation
import LowtideKit

/// Downloads original files to Caches so the engine can schedule them back to
/// back with no gap.
///
/// A dropped connection doesn't lose the download: it resumes from the last
/// byte (URLSession resume data, an HTTP Range request) with growing waits
/// between tries, and a file shorter than the server said is thrown away.
/// shortcut: a track plays only once its whole file is downloaded; the next
/// two tracks are prefetched so only the first has a wait. Upgrade to
/// progressive streaming (AudioFileStream + AVAudioConverter over a partial
/// file) if start time on slow networks becomes a complaint.
actor TrackCache {
    static let limitBytes = 4 * 1024 * 1024 * 1024 // 4 GB

    private let directory: URL
    private let session: URLSession
    private let policy = RetryPolicy()
    private var downloads: [String: Task<URL, Error>] = [:]

    init() {
        directory = URL.cachesDirectory.appending(path: "Tracks", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30 // no bytes for 30 s: try again
        config.timeoutIntervalForResource = 60 * 30
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        session = URLSession(configuration: config)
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
        let task = Task<URL, Error> { [session, policy] in
            let temp = try await Self.download(url, session: session, policy: policy)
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

    /// Starts the download in the background without waiting for it.
    func warm(_ song: Song, client: SubsonicClient) {
        Task { _ = try? await file(for: song, client: client) }
    }

    /// Throws away a cached file that turned out not to play (cut short, or
    /// the server sent an error page), so the next try downloads it again.
    func discard(_ song: Song, transcoded: Bool = false) {
        try? FileManager.default.removeItem(at: localFile(for: song, transcoded: transcoded))
    }

    private static func download(_ url: URL, session: URLSession, policy: RetryPolicy) async throws -> URL {
        var resumeData: Data?
        var attempt = 0
        while true {
            try Task.checkCancellation()
            do {
                let (temp, response) = if let data = resumeData {
                    try await session.download(resumeFrom: data)
                } else {
                    try await session.download(from: url)
                }
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    throw SubsonicError.http(http.statusCode)
                }
                // Subsonic servers report errors as a small JSON body with status 200.
                if response.mimeType?.hasPrefix("application/json") == true || response.mimeType == "text/xml" {
                    throw SubsonicError.badResponse
                }
                let size = (try? temp.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
                if response.expectedContentLength > 0, size < response.expectedContentLength {
                    throw URLError(.networkConnectionLost)
                }
                return temp
            } catch {
                attempt += 1
                guard attempt < policy.maxAttempts, RetryPolicy.isRetryable(error), !Task.isCancelled else { throw error }
                resumeData = (error as? URLError)?.downloadTaskResumeData
                try await Task.sleep(for: policy.delay(beforeRetry: attempt))
            }
        }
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
