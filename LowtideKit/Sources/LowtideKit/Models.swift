import Foundation

/// A song as the server describes it. Fields beyond the Subsonic basics come
/// from OpenSubsonic (bitDepth, samplingRate, channelCount) and are optional.
public struct Song: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let album: String?
    public let albumId: String?
    public let artist: String?
    public let artistId: String?
    public let track: Int?
    public let discNumber: Int?
    public let year: Int?
    public let duration: Int?
    public let coverArt: String?
    public let suffix: String?
    public let contentType: String?
    public let bitRate: Int?
    public let bitDepth: Int?
    public let samplingRate: Int?
    public let channelCount: Int?
    public let starred: String?

    public init(
        id: String, title: String, album: String? = nil, albumId: String? = nil,
        artist: String? = nil, artistId: String? = nil, track: Int? = nil,
        discNumber: Int? = nil, year: Int? = nil, duration: Int? = nil,
        coverArt: String? = nil, suffix: String? = nil, contentType: String? = nil,
        bitRate: Int? = nil, bitDepth: Int? = nil, samplingRate: Int? = nil,
        channelCount: Int? = nil, starred: String? = nil
    ) {
        self.id = id; self.title = title; self.album = album; self.albumId = albumId
        self.artist = artist; self.artistId = artistId; self.track = track
        self.discNumber = discNumber; self.year = year; self.duration = duration
        self.coverArt = coverArt; self.suffix = suffix; self.contentType = contentType
        self.bitRate = bitRate; self.bitDepth = bitDepth; self.samplingRate = samplingRate
        self.channelCount = channelCount; self.starred = starred
    }

    public var quality: AudioQuality { AudioQuality(song: self) }
}

public struct Album: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let artist: String?
    public let artistId: String?
    public let coverArt: String?
    public let songCount: Int?
    public let duration: Int?
    public let year: Int?
    public let genre: String?
    public let song: [Song]?

    public init(
        id: String, name: String, artist: String? = nil, artistId: String? = nil,
        coverArt: String? = nil, songCount: Int? = nil, duration: Int? = nil,
        year: Int? = nil, genre: String? = nil, song: [Song]? = nil
    ) {
        self.id = id; self.name = name; self.artist = artist; self.artistId = artistId
        self.coverArt = coverArt; self.songCount = songCount; self.duration = duration
        self.year = year; self.genre = genre; self.song = song
    }

    /// Songs in disc, then track order.
    public var songs: [Song] {
        (song ?? []).sorted {
            ($0.discNumber ?? 1, $0.track ?? 0) < ($1.discNumber ?? 1, $1.track ?? 0)
        }
    }
}

public struct Artist: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let coverArt: String?
    public let albumCount: Int?
    public let album: [Album]?

    public init(id: String, name: String, coverArt: String? = nil, albumCount: Int? = nil, album: [Album]? = nil) {
        self.id = id; self.name = name; self.coverArt = coverArt
        self.albumCount = albumCount; self.album = album
    }
}

public struct Playlist: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let songCount: Int?
    public let duration: Int?
    public let coverArt: String?
    public let entry: [Song]?

    public init(id: String, name: String, songCount: Int? = nil, duration: Int? = nil, coverArt: String? = nil, entry: [Song]? = nil) {
        self.id = id; self.name = name; self.songCount = songCount
        self.duration = duration; self.coverArt = coverArt; self.entry = entry
    }
}

public struct SearchResults: Codable, Hashable, Sendable {
    public let artist: [Artist]?
    public let album: [Album]?
    public let song: [Song]?

    public static let empty = SearchResults(artist: nil, album: nil, song: nil)
    public var isEmpty: Bool {
        (artist ?? []).isEmpty && (album ?? []).isEmpty && (song ?? []).isEmpty
    }
}

/// Everything the user has hearted.
public struct Starred: Codable, Hashable, Sendable {
    public let song: [Song]?
    public let album: [Album]?

    public init(song: [Song]? = nil, album: [Album]? = nil) {
        self.song = song; self.album = album
    }

    public static let empty = Starred()
    public var songs: [Song] { song ?? [] }
    public var albums: [Album] { album ?? [] }
}

public enum StarTarget: Hashable, Sendable {
    case song(String), album(String)

    var queryItem: URLQueryItem {
        switch self {
        case .song(let id): URLQueryItem(name: "id", value: id)
        case .album(let id): URLQueryItem(name: "albumId", value: id)
        }
    }
}

/// What "Keep Favorites on This iPhone" holds: every hearted song and every
/// song on a hearted album, each once.
public enum OfflinePlan {
    /// Album songs in track order first, then loose favorite songs.
    public static func songs(favorites: [Song], albums: [Album]) -> [Song] {
        var seen = Set<String>()
        return (albums.flatMap(\.songs) + favorites).filter { seen.insert($0.id).inserted }
    }

    /// Files on the device that are no longer wanted.
    public static func removals(onDevice: Set<String>, wanted: [Song]) -> Set<String> {
        onDevice.subtracting(wanted.map(\.id))
    }
}

/// Album list orderings supported by getAlbumList2.
public enum AlbumListType: String, Sendable, CaseIterable {
    case newest, recent, frequent, random, starred
    case alphabeticalByName, alphabeticalByArtist
}
