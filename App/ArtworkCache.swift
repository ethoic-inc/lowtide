import LowtideKit
import UIKit

/// Cover art keyed by the server's cover id. Subsonic URLs carry a fresh salt on
/// every request, so URL-based caches (AsyncImage, URLCache) never hit; this does.
@MainActor
final class ArtworkCache {
    var client: SubsonicClient?
    private let memory = NSCache<NSString, UIImage>()
    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    private let directory: URL = {
        let url = URL.cachesDirectory.appending(path: "Artwork", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    init() { memory.countLimit = 300 }

    func cached(_ id: String?, size: Int) -> UIImage? {
        guard let id else { return nil }
        return memory.object(forKey: key(id, size) as NSString)
    }

    /// The asked-for size if it's in memory, else any other size already there,
    /// so big art can show a smaller copy while it loads.
    func cachedAny(_ id: String?, preferring size: Int) -> UIImage? {
        guard let id else { return nil }
        for candidate in [size, 900, 600, 300, 120] {
            if let hit = memory.object(forKey: key(id, candidate) as NSString) { return hit }
        }
        return nil
    }

    func image(_ id: String?, size: Int = 600) async -> UIImage? {
        guard let id, let client else { return nil }
        let key = key(id, size)
        if let hit = memory.object(forKey: key as NSString) { return hit }
        if let task = inFlight[key] { return await task.value }

        let file = directory.appending(path: key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? key)
        let task = Task<UIImage?, Never> {
            if let data = try? Data(contentsOf: file), let image = UIImage(data: data) {
                return image
            }
            guard let url = client.coverArtURL(id, size: size),
                  let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data) else { return nil }
            try? data.write(to: file, options: .atomic)
            return image
        }
        inFlight[key] = task
        let image = await task.value
        inFlight[key] = nil
        if let image { memory.setObject(image, forKey: key as NSString) }
        return image
    }

    private func key(_ id: String, _ size: Int) -> String { "\(id)@\(size)" }
}
