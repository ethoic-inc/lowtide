import CryptoKit
import Foundation
import LowtideKit
import Observation
import SwiftUI
import UIKit

/// Saved stations. They live on the music server (Subsonic internet radio), so a
/// station hearted here shows up in Navidrome's web player and other apps too.
///
/// Navidrome lets only admins add or remove stations. For everyone else, and
/// when the server can't be reached, hearts are kept on this iPhone instead,
/// with a one-time note saying so.
@Observable
final class RadioLibrary {
    var client: SubsonicClient?
    let directory: RadioBrowserClient

    /// Server stations first, then ones kept only on this iPhone.
    private(set) var saved: [RadioStation] = []
    private(set) var loaded = false
    /// A quiet, one-time note (e.g. "kept on this iPhone"), shown under the Saved header.
    var notice: String?

    @ObservationIgnored private var serverStations: [RadioStation] = []
    @ObservationIgnored private var localStations: [RadioStation] = []
    /// Directory details (favicon, tags, codec) for saved stations, keyed by stream.
    @ObservationIgnored private var details: [String: RadioStation] = [:]
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let localKey = "radio.localStations"
    @ObservationIgnored private let detailsKey = "radio.stationDetails"

    init() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        directory = RadioBrowserClient(userAgent: "Lowtide/\(version)")
        localStations = load(localKey) ?? []
        details = load(detailsKey) ?? [:]
        rebuild()
    }

    func isSaved(_ station: RadioStation) -> Bool { saved.contains { $0.id == station.id } }

    /// The saved copy (with its server id) when there is one, else the station as given.
    func resolved(_ station: RadioStation) -> RadioStation {
        saved.first { $0.id == station.id } ?? station.merging(details: details[station.id])
    }

    func refresh() async {
        guard let client else { return }
        do {
            serverStations = try await client.internetRadioStations().compactMap(\.station)
            loaded = true
            rebuild()
        } catch {
            loaded = true
        }
    }

    func toggle(_ station: RadioStation) {
        if isSaved(station) { remove(station) } else { save(station) }
    }

    func save(_ station: RadioStation) {
        remember(details: station)
        guard let client else { keepLocally(station); return }
        // Show it right away; the server's id arrives with the refresh.
        serverStations.append(station)
        rebuild()
        Task {
            do {
                try await client.createInternetRadioStation(name: station.name, streamURL: station.streamURL, homepage: station.homepage)
                await refresh()
            } catch {
                serverStations.removeAll { $0.id == station.id }
                keepLocally(station)
                notice = Self.message(for: error)
            }
        }
    }

    func remove(_ station: RadioStation) {
        let target = resolved(station)
        if localStations.contains(where: { $0.id == target.id }) {
            localStations.removeAll { $0.id == target.id }
            store(localStations, localKey)
            rebuild()
            return
        }
        guard let id = target.serverID, let client else { return }
        let before = serverStations
        serverStations.removeAll { $0.id == target.id }
        rebuild()
        Task {
            do {
                try await client.deleteInternetRadioStation(id: id)
            } catch {
                serverStations = before
                rebuild()
                notice = (error as? SubsonicError)?.isNotAuthorized == true
                    ? "Your server only lets admins remove stations, so this one stays."
                    : "Couldn't reach your server, so the station is still saved."
            }
        }
    }

    func signOut() {
        client = nil
        serverStations = []
        loaded = false
        notice = nil
        rebuild()
    }

    // MARK: Private

    private func keepLocally(_ station: RadioStation) {
        guard !localStations.contains(where: { $0.id == station.id }) else { return }
        var local = station
        local.serverID = nil
        localStations.append(local)
        store(localStations, localKey)
        rebuild()
    }

    private func remember(details station: RadioStation) {
        guard station.uuid != nil else { return }
        details[station.id] = station
        store(details, detailsKey)
    }

    private func rebuild() {
        var seen = Set<String>()
        saved = (serverStations + localStations)
            .filter { seen.insert($0.id).inserted }
            .map { $0.merging(details: details[$0.id]) }
    }

    static func message(for error: Error) -> String {
        if (error as? SubsonicError)?.isNotAuthorized == true {
            return "Saved on this iPhone. Your server only lets admins add stations."
        }
        return "Saved on this iPhone. Your server couldn't be reached."
    }

    private func load<T: Decodable>(_ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func store<T: Encodable>(_ value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}

/// Station logos from Radio Browser's favicon links, cached on disk.
/// Stations without one (or with a broken one) get Lowtide's own tile.
@MainActor
final class RadioArtwork {
    private let memory = NSCache<NSString, UIImage>()
    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    private var failed = Set<String>()
    private let folder: URL = {
        let url = URL.cachesDirectory.appending(path: "RadioArtwork", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    func cached(_ station: RadioStation) -> UIImage? {
        memory.object(forKey: station.id as NSString)
    }

    /// The favicon, or the fallback tile for the Lock Screen and CarPlay.
    func imageOrFallback(for station: RadioStation) async -> UIImage {
        if let image = await image(for: station) { return image }
        return Self.fallback(for: station)
    }

    func image(for station: RadioStation) async -> UIImage? {
        let key = station.id
        if let hit = memory.object(forKey: key as NSString) { return hit }
        guard var url = station.favicon, !failed.contains(key) else { return nil }
        if let task = inFlight[key] { return await task.value }
        // Plain-http logos are blocked outside media loads; most hosts serve https too.
        if url.scheme == "http", var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            parts.scheme = "https"
            url = parts.url ?? url
        }
        let file = folder.appending(path: Self.fileName(key))
        let task = Task<UIImage?, Never> {
            if let data = try? Data(contentsOf: file), let image = UIImage(data: data) { return image }
            var request = URLRequest(url: url, timeoutInterval: 10)
            request.setValue("Lowtide", forHTTPHeaderField: "User-Agent")
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false,
                  let image = UIImage(data: data), image.size.width >= 16 else { return nil }
            try? data.write(to: file, options: .atomic)
            return image
        }
        inFlight[key] = task
        let image = await task.value
        inFlight[key] = nil
        if let image { memory.setObject(image, forKey: key as NSString) } else { failed.insert(key) }
        return image
    }

    static func fileName(_ key: String) -> String {
        SHA256.hash(data: Data(key.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    /// Lowtide's tile, drawn at 300 pt for system surfaces.
    static func fallback(for station: RadioStation) -> UIImage {
        let renderer = ImageRenderer(content: StationFallbackArt(name: station.name).frame(width: 300, height: 300))
        renderer.scale = 2
        return renderer.uiImage ?? UIImage()
    }
}
