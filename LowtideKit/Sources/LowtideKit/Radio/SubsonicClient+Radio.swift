import Foundation

/// A station saved on the music server (Subsonic `internetRadioStation`).
public struct InternetRadioStation: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let streamUrl: String
    public let homePageUrl: String?

    public init(id: String, name: String, streamUrl: String, homePageUrl: String? = nil) {
        self.id = id; self.name = name; self.streamUrl = streamUrl; self.homePageUrl = homePageUrl
    }

    public var station: RadioStation? {
        guard let url = RadioBrowserStation.url(streamUrl) else { return nil }
        return RadioStation(serverID: id, name: name, streamURL: url, homepage: homePageUrl.flatMap(RadioBrowserStation.url))
    }
}

struct InternetRadioStationList: Decodable { let internetRadioStation: [InternetRadioStation]? }

extension SubsonicError {
    /// The server says this user may not change radio stations (Navidrome lets
    /// only admins add or remove them). Code 50 is "not authorized".
    public var isNotAuthorized: Bool {
        if case .server(50, _) = self { return true }
        if case .http(403) = self { return true }
        return false
    }
}

extension SubsonicClient {
    public func internetRadioStations() async throws -> [InternetRadioStation] {
        let list: InternetRadioStationList? = try await get("getInternetRadioStations", key: "internetRadioStations")
        return list?.internetRadioStation ?? []
    }

    public func createInternetRadioStation(name: String, streamURL: URL, homepage: URL?) async throws {
        let _: Empty? = try await get("createInternetRadioStation", Self.radioParams(name: name, streamURL: streamURL, homepage: homepage), key: nil)
    }

    public func updateInternetRadioStation(id: String, name: String, streamURL: URL, homepage: URL?) async throws {
        let _: Empty? = try await get("updateInternetRadioStation",
                                      [.init(name: "id", value: id)] + Self.radioParams(name: name, streamURL: streamURL, homepage: homepage), key: nil)
    }

    public func deleteInternetRadioStation(id: String) async throws {
        let _: Empty? = try await get("deleteInternetRadioStation", [.init(name: "id", value: id)], key: nil)
    }

    static func radioParams(name: String, streamURL: URL, homepage: URL?) -> [URLQueryItem] {
        var items: [URLQueryItem] = [.init(name: "streamUrl", value: streamURL.absoluteString), .init(name: "name", value: name)]
        if let homepage { items.append(.init(name: "homepageUrl", value: homepage.absoluteString)) }
        return items
    }
}
