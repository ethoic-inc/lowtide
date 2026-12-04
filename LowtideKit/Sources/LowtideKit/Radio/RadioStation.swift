import Foundation

/// An internet radio station, from Radio Browser or saved on the music server.
///
/// Radio Browser stations carry a `uuid`, favicon, tags and codec. Stations saved
/// on the server (Subsonic `internetRadioStation`) carry a `serverID` and only a
/// name, stream and homepage; `merging(details:)` fills in the rest when known.
public struct RadioStation: Codable, Hashable, Identifiable, Sendable {
    /// Radio Browser's `stationuuid`.
    public var uuid: String?
    /// The music server's id, once the station is saved there.
    public var serverID: String?
    public var name: String
    public var streamURL: URL
    public var homepage: URL?
    public var favicon: URL?
    public var tags: [String]
    public var countryCode: String?
    public var codec: String?
    /// kbps; 0 or nil when the directory doesn't know.
    public var bitrate: Int?
    public var isHLS: Bool
    public var votes: Int?
    public var clickCount: Int?

    public init(
        uuid: String? = nil, serverID: String? = nil, name: String, streamURL: URL,
        homepage: URL? = nil, favicon: URL? = nil, tags: [String] = [], countryCode: String? = nil,
        codec: String? = nil, bitrate: Int? = nil, isHLS: Bool = false, votes: Int? = nil, clickCount: Int? = nil
    ) {
        self.uuid = uuid; self.serverID = serverID; self.name = name; self.streamURL = streamURL
        self.homepage = homepage; self.favicon = favicon; self.tags = tags; self.countryCode = countryCode
        self.codec = codec; self.bitrate = bitrate; self.isHLS = isHLS; self.votes = votes; self.clickCount = clickCount
    }

    /// The stream is the station's identity: the server keeps no Radio Browser id.
    public var id: String { Self.key(streamURL) }

    /// Matches `http://x/live/` with `https://x/live`, so a saved station finds its directory entry.
    public static func key(_ url: URL) -> String {
        var text = url.absoluteString.lowercased()
        if let range = text.range(of: "://") { text = String(text[range.upperBound...]) }
        while text.hasSuffix("/") { text.removeLast() }
        return text
    }

    /// "FLAC", "AAC 320", "MP3 128", or nil when the directory doesn't say.
    public var qualityLabel: String? {
        let format = codec.map { $0.uppercased() }.flatMap { $0.isEmpty || $0 == "UNKNOWN" ? nil : $0 }
        let kbps = bitrate.flatMap { $0 > 0 ? $0 : nil }
        switch (format, kbps) {
        case let (format?, _) where Self.losslessCodecs.contains(format): return format
        case let (format?, kbps?): return "\(format) \(kbps)"
        case let (format?, nil): return format
        case let (nil, kbps?): return "\(kbps) kbps"
        default: return nil
        }
    }

    public var isLossless: Bool { codec.map { Self.losslessCodecs.contains($0.uppercased()) } ?? false }

    static let losslessCodecs: Set<String> = ["FLAC", "ALAC", "WAV"]
    /// Containers AVPlayer can't open. Radio Browser lists plenty of Ogg streams.
    static let unplayableCodecs: Set<String> = ["OGG", "OPUS", "VORBIS", "WMA", "FLV"]

    /// Whether AVPlayer can be expected to play it. Unknown codecs get the benefit of the doubt.
    public var isPlayable: Bool {
        guard let codec = codec?.uppercased() else { return true }
        return !Self.unplayableCodecs.contains(codec)
    }

    /// Addresses to try, in order. Plain-http streams try https first: iOS
    /// blocks plain http here, and most stream hosts serve both.
    public var streamCandidates: [URL] {
        guard streamURL.scheme?.lowercased() == "http",
              var parts = URLComponents(url: streamURL, resolvingAgainstBaseURL: false) else { return [streamURL] }
        parts.scheme = "https"
        if parts.port == 80 { parts.port = nil }
        guard let secure = parts.url else { return [streamURL] }
        return [secure, streamURL]
    }

    /// Up to three tags, for a row's second line.
    public var tagLine: String? {
        let shown = tags.prefix(3).map { $0.capitalized }
        return shown.isEmpty ? nil : shown.joined(separator: " · ")
    }

    /// A saved station keeps its own name, stream and server id, and takes the
    /// directory's artwork, tags and quality.
    public func merging(details: RadioStation?) -> RadioStation {
        guard let details else { return self }
        var merged = details
        merged.serverID = serverID ?? details.serverID
        merged.name = name
        merged.streamURL = streamURL
        merged.homepage = homepage ?? details.homepage
        return merged
    }
}

// MARK: Radio Browser JSON

/// Radio Browser's station record. Only the fields Lowtide uses.
struct RadioBrowserStation: Decodable {
    let stationuuid: String?
    let name: String?
    let url: String?
    let url_resolved: String?
    let homepage: String?
    let favicon: String?
    let tags: String?
    let countrycode: String?
    let codec: String?
    let bitrate: Int?
    let hls: Int?
    let votes: Int?
    let clickcount: Int?

    var station: RadioStation? {
        let resolved = url_resolved.flatMap(Self.url) ?? url.flatMap(Self.url)
        guard let resolved, let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        return RadioStation(
            uuid: stationuuid, name: name, streamURL: resolved,
            homepage: homepage.flatMap(Self.url), favicon: favicon.flatMap(Self.url),
            tags: (tags ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty },
            countryCode: countrycode.flatMap { $0.isEmpty ? nil : $0 }, codec: codec, bitrate: bitrate,
            isHLS: hls == 1, votes: votes, clickCount: clickcount
        )
    }

    static func url(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host() != nil else { return nil }
        return url
    }
}

/// A genre from `/json/tags`.
public struct RadioTag: Decodable, Hashable, Identifiable, Sendable {
    public let name: String
    public let stationcount: Int
    public var id: String { name }

    public init(name: String, stationcount: Int) { self.name = name; self.stationcount = stationcount }
}

// MARK: Now playing text

/// The song a station says it's playing, from ICY `StreamTitle` ("Artist - Title").
public struct StreamTitle: Hashable, Sendable {
    public let title: String
    public let artist: String?

    public init(title: String, artist: String?) { self.title = title; self.artist = artist }

    /// nil for empty titles and the filler some stations send between songs.
    public init?(icy raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: "'\"")))
        guard !text.isEmpty, text != "-", !Self.filler.contains(text.lowercased()) else { return nil }
        if let range = text.range(of: " - ") {
            let artist = text[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            let title = text[range.upperBound...].trimmingCharacters(in: .whitespaces)
            if !artist.isEmpty, !title.isEmpty {
                self.init(title: title, artist: artist)
                return
            }
        }
        self.init(title: text, artist: nil)
    }

    static let filler: Set<String> = ["unknown", "untitled", "n/a", "null", "advertisement", "live"]
}
