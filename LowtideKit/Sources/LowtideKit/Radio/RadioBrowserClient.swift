import Foundation

public enum RadioBrowserError: Error, Equatable, LocalizedError, Sendable {
    case noServers
    case http(Int)
    case badResponse

    public var errorDescription: String? {
        switch self {
        case .noServers: "Couldn't reach the radio directory."
        case .http(let code): "The radio directory answered with error \(code)."
        case .badResponse: "The radio directory sent something unexpected."
        }
    }
}

/// A search of Radio Browser's `/json/stations/search`.
public struct RadioQuery: Hashable, Sendable {
    public enum Order: String, Sendable { case clickcount, votes, name, bitrate, random }

    public var name: String?
    public var tag: String?
    public var countryCode: String?
    public var codec: String?
    public var bitrateMin: Int?
    public var order: Order = .clickcount
    public var limit = 40

    public init(name: String? = nil, tag: String? = nil, countryCode: String? = nil, codec: String? = nil,
                bitrateMin: Int? = nil, order: Order = .clickcount, limit: Int = 40) {
        self.name = name; self.tag = tag; self.countryCode = countryCode; self.codec = codec
        self.bitrateMin = bitrateMin; self.order = order; self.limit = limit
    }

    var queryItems: [URLQueryItem] {
        var items: [URLQueryItem] = []
        func add(_ name: String, _ value: String?) {
            if let value = value?.trimmingCharacters(in: .whitespaces), !value.isEmpty { items.append(.init(name: name, value: value)) }
        }
        add("name", name)
        add("tag", tag)
        if tag != nil { add("tagExact", "true") }
        add("countrycode", countryCode?.uppercased())
        add("codec", codec)
        add("bitrateMin", bitrateMin.map(String.init))
        add("order", order.rawValue)
        // Most clicks, most votes and highest bitrate first; names A to Z.
        add("reverse", order == .name || order == .random ? "false" : "true")
        add("hidebroken", "true")
        add("limit", String(limit))
        return items
    }
}

/// Radio Browser (radio-browser.info): a free, keyless, CC0 directory of stations.
///
/// The service is a pool of mirrors. Following its guidance, the client looks the
/// mirrors up in DNS, picks one at random and moves to another when one fails.
public actor RadioBrowserClient {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    public typealias Resolver = @Sendable () async -> [String]

    /// Used when DNS gives nothing (offline at launch, a blocked lookup).
    public static let fallbackServers = ["de1.api.radio-browser.info", "nl1.api.radio-browser.info", "at1.api.radio-browser.info"]

    let userAgent: String
    let transport: Transport
    let resolver: Resolver
    private var servers: [String] = []

    /// `userAgent` names the app and version, never the person ("Lowtide/0.1.0").
    public init(
        userAgent: String,
        transport: @escaping Transport = { try await URLSession.shared.data(for: $0) },
        resolver: @escaping Resolver = { await RadioBrowserServers.lookUp() }
    ) {
        self.userAgent = userAgent
        self.transport = transport
        self.resolver = resolver
    }

    // MARK: Endpoints

    public func search(_ query: RadioQuery) async throws -> [RadioStation] {
        try await stations("json/stations/search", query.queryItems)
    }

    /// The most played stations everywhere.
    public func topClicked(limit: Int = 40) async throws -> [RadioStation] {
        try await stations("json/stations/topclick/\(limit)", [.init(name: "hidebroken", value: "true")])
    }

    public func topVoted(limit: Int = 40) async throws -> [RadioStation] {
        try await stations("json/stations/topvote/\(limit)", [.init(name: "hidebroken", value: "true")])
    }

    /// Genres with the most working stations.
    public func tags(limit: Int = 60) async throws -> [RadioTag] {
        let data = try await get("json/tags", [
            .init(name: "order", value: "stationcount"),
            .init(name: "reverse", value: "true"),
            .init(name: "hidebroken", value: "true"),
            .init(name: "limit", value: String(limit)),
        ])
        guard let tags = try? JSONDecoder().decode([RadioTag].self, from: data) else { throw RadioBrowserError.badResponse }
        return tags.filter { !$0.name.isEmpty }
    }

    /// Counts a play, as the directory asks clients to when a station starts.
    public func countClick(uuid: String) async {
        _ = try? await get("json/url/\(uuid)", [])
    }

    // MARK: Plumbing

    func stations(_ path: String, _ items: [URLQueryItem]) async throws -> [RadioStation] {
        let data = try await get(path, items)
        guard let records = try? JSONDecoder().decode([RadioBrowserStation].self, from: data) else {
            throw RadioBrowserError.badResponse
        }
        // The same stream is often listed twice; keep the first (most popular).
        var seen = Set<String>()
        return records.compactMap(\.station).filter { $0.isPlayable && seen.insert($0.id).inserted }
    }

    public func request(server: String, path: String, items: [URLQueryItem]) -> URLRequest {
        var components = URLComponents()
        components.scheme = "https"
        components.host = server
        components.path = "/" + path
        components.queryItems = items.isEmpty ? nil : items
        var request = URLRequest(url: components.url!, timeoutInterval: 12)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    /// Tries up to three mirrors. A mirror that fails moves to the back of the line.
    func get(_ path: String, _ items: [URLQueryItem]) async throws -> Data {
        if servers.isEmpty {
            let found = await resolver()
            servers = (found.isEmpty ? Self.fallbackServers : found).shuffled()
        }
        guard !servers.isEmpty else { throw RadioBrowserError.noServers }
        var lastError: Error = RadioBrowserError.noServers
        for _ in 0..<min(3, servers.count) {
            let server = servers[0]
            do {
                let (data, response) = try await transport(request(server: server, path: path, items: items))
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    throw RadioBrowserError.http(http.statusCode)
                }
                return data
            } catch is CancellationError {
                throw CancellationError()
            } catch RadioBrowserError.http(let code) where (400..<500).contains(code) {
                throw RadioBrowserError.http(code) // our request is wrong; another mirror won't help
            } catch {
                lastError = error
                servers.append(servers.removeFirst())
            }
        }
        throw lastError
    }

    /// The mirror the next request goes to, for tests.
    var currentServer: String? { servers.first }
}

/// Finds Radio Browser's mirrors: every address behind `all.api.radio-browser.info`,
/// turned back into its name (`de1.api.radio-browser.info`) so TLS checks pass.
public enum RadioBrowserServers {
    public static func lookUp() async -> [String] {
        await Task.detached { resolve("all.api.radio-browser.info") }.value
    }

    static func resolve(_ host: String) -> [String] {
        var hints = addrinfo()
        hints.ai_socktype = SOCK_STREAM
        var first: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, "443", &hints, &first) == 0, let first else { return [] }
        defer { freeaddrinfo(first) }
        var names = Set<String>()
        var pointer: UnsafeMutablePointer<addrinfo>? = first
        while let info = pointer {
            var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(info.pointee.ai_addr, info.pointee.ai_addrlen, &name, socklen_t(name.count), nil, 0, NI_NAMEREQD) == 0 {
                let host = String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
                if host.hasSuffix(".radio-browser.info") { names.insert(host) }
            }
            pointer = info.pointee.ai_next
        }
        return names.sorted()
    }
}
