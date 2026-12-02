import CryptoKit
import Foundation

/// Where a server lives and who is signing in.
public struct ServerAccount: Codable, Hashable, Sendable {
    public var url: URL
    public var username: String
    public var password: String

    public init(url: URL, username: String, password: String) {
        self.url = url; self.username = username; self.password = password
    }

    /// Accepts "music.example.com", "http://10.0.0.5:4533/" and the like.
    public static func normalizedURL(_ text: String) -> URL? {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.contains("://") { trimmed = "https://" + trimmed }
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host() != nil else { return nil }
        return url
    }
}

public enum SubsonicError: Error, Equatable, LocalizedError, Sendable {
    case server(code: Int, message: String)
    case http(Int)
    case badResponse

    public var errorDescription: String? {
        switch self {
        case .server(40, _), .server(41, _): "Wrong username or password."
        case .server(_, let message): message
        case .http(let code): "The server answered with error \(code)."
        case .badResponse: "That doesn't look like a music server."
        }
    }
}

/// A small client for the OpenSubsonic API (Navidrome, Gonic, Airsonic and others).
public struct SubsonicClient: Sendable {
    public static let apiVersion = "1.16.1"
    public static let clientName = "Lowtide"

    public let account: ServerAccount
    let session: URLSession
    let makeSalt: @Sendable () -> String

    public init(
        account: ServerAccount,
        session: URLSession = .shared,
        makeSalt: @escaping @Sendable () -> String = { SubsonicClient.randomSalt() }
    ) {
        self.account = account
        self.session = session
        self.makeSalt = makeSalt
    }

    public static func randomSalt() -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        return String((0..<12).map { _ in chars.randomElement()! })
    }

    /// Token auth: t = md5(password + salt). The password itself never leaves the device.
    public static func token(password: String, salt: String) -> String {
        Insecure.MD5.hash(data: Data((password + salt).utf8))
            .map { String(format: "%02x", $0) }.joined()
    }

    // MARK: URLs

    public func url(_ endpoint: String, _ params: [URLQueryItem] = []) -> URL {
        let salt = makeSalt()
        var components = URLComponents(
            url: account.url.appending(path: "rest/\(endpoint)"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "u", value: account.username),
            URLQueryItem(name: "t", value: Self.token(password: account.password, salt: salt)),
            URLQueryItem(name: "s", value: salt),
            URLQueryItem(name: "v", value: Self.apiVersion),
            URLQueryItem(name: "c", value: Self.clientName),
            URLQueryItem(name: "f", value: "json"),
        ] + params
        return components.url!
    }

    /// The original file, untouched. `format=raw` asks the server not to transcode,
    /// so a 24-bit FLAC arrives as a 24-bit FLAC. Pass `transcodeTo` only for files
    /// the device can't decode (Ogg Vorbis, for one).
    public func streamURL(songID: String, transcodeTo format: String? = nil) -> URL {
        var params: [URLQueryItem] = [.init(name: "id", value: songID), .init(name: "format", value: format ?? "raw")]
        if format != nil { params.append(.init(name: "maxBitRate", value: "320")) }
        return url("stream", params)
    }

    /// The original file for keeping on the device. Unlike `stream`, servers
    /// don't count a download as a play.
    public func downloadURL(songID: String) -> URL {
        url("download", [.init(name: "id", value: songID)])
    }

    public func coverArtURL(_ id: String?, size: Int = 600) -> URL? {
        guard let id else { return nil }
        return url("getCoverArt", [.init(name: "id", value: id), .init(name: "size", value: String(size))])
    }

    // MARK: Requests

    func get<T: Decodable>(_ endpoint: String, _ params: [URLQueryItem] = [], key: String?) async throws -> T? {
        let (data, response) = try await session.data(from: url(endpoint, params))
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw SubsonicError.http(http.statusCode)
        }
        return try Self.decode(T.self, from: data, key: key)
    }

    /// Unwraps `{"subsonic-response": {"status": "ok", "<key>": ...}}`.
    public static func decode<T: Decodable>(_ type: T.Type, from data: Data, key: String?) throws -> T? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let body = root["subsonic-response"] as? [String: Any] else {
            throw SubsonicError.badResponse
        }
        if body["status"] as? String != "ok" {
            let error = body["error"] as? [String: Any]
            throw SubsonicError.server(
                code: error?["code"] as? Int ?? 0,
                message: error?["message"] as? String ?? "The server refused the request."
            )
        }
        guard let key else { return nil }
        guard let value = body[key] else { return nil }
        let json = try JSONSerialization.data(withJSONObject: value)
        return try JSONDecoder().decode(T.self, from: json)
    }

    public func ping() async throws {
        let _: Empty? = try await get("ping", key: nil)
    }

    public func albumList(_ type: AlbumListType, size: Int = 30, offset: Int = 0) async throws -> [Album] {
        let list: AlbumList? = try await get("getAlbumList2", [
            .init(name: "type", value: type.rawValue),
            .init(name: "size", value: String(size)),
            .init(name: "offset", value: String(offset)),
        ], key: "albumList2")
        return list?.album ?? []
    }

    public func album(id: String) async throws -> Album? {
        try await get("getAlbum", [.init(name: "id", value: id)], key: "album")
    }

    public func artists() async throws -> [Artist] {
        let index: ArtistIndex? = try await get("getArtists", key: "artists")
        return (index?.index ?? []).flatMap { $0.artist ?? [] }
    }

    public func artist(id: String) async throws -> Artist? {
        try await get("getArtist", [.init(name: "id", value: id)], key: "artist")
    }

    public func playlists() async throws -> [Playlist] {
        let list: PlaylistList? = try await get("getPlaylists", key: "playlists")
        return list?.playlist ?? []
    }

    public func playlist(id: String) async throws -> Playlist? {
        try await get("getPlaylist", [.init(name: "id", value: id)], key: "playlist")
    }

    public func randomSongs(size: Int = 50) async throws -> [Song] {
        let list: SongList? = try await get("getRandomSongs", [.init(name: "size", value: String(size))], key: "randomSongs")
        return list?.song ?? []
    }

    public func search(_ query: String) async throws -> SearchResults {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return .empty }
        return try await get("search3", [
            .init(name: "query", value: trimmed),
            .init(name: "artistCount", value: "8"),
            .init(name: "albumCount", value: "12"),
            .init(name: "songCount", value: "25"),
        ], key: "searchResult3") ?? .empty
    }

    /// Favorites: hearts on songs and albums, kept on the server so every device sees them.
    public func setStarred(_ starred: Bool, _ target: StarTarget) async throws {
        let _: Empty? = try await get(starred ? "star" : "unstar", [target.queryItem], key: nil)
    }

    public func starred() async throws -> Starred {
        try await get("getStarred2", key: "starred2") ?? .empty
    }

    /// Tells the server a song is playing (`submission: false`) or was played.
    public func scrobble(songID: String, submission: Bool) async throws {
        let _: Empty? = try await get("scrobble", [
            .init(name: "id", value: songID),
            .init(name: "submission", value: submission ? "true" : "false"),
        ], key: nil)
    }
}

struct Empty: Decodable {}
struct AlbumList: Decodable { let album: [Album]? }
struct SongList: Decodable { let song: [Song]? }
struct PlaylistList: Decodable { let playlist: [Playlist]? }
struct ArtistIndex: Decodable {
    struct Group: Decodable { let artist: [Artist]? }
    let index: [Group]?
}
