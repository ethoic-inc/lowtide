import Foundation
import Synchronization
import Testing
@testable import LowtideKit

/// Fixtures only: nothing here touches the network.
struct RadioBrowserTests {
    static let stationsJSON = """
    [
      {"stationuuid":"u1","name":" Tide FM ","url":"http://tide.example/stream.pls","url_resolved":"https://tide.example/live",
       "homepage":"https://tide.example","favicon":"https://tide.example/icon.png","tags":"Jazz, ambient,,chill",
       "countrycode":"US","codec":"AAC","bitrate":320,"hls":0,"votes":12,"clickcount":40},
      {"stationuuid":"u2","name":"Tide FM mirror","url":"https://tide.example/live/","url_resolved":"",
       "codec":"MP3","bitrate":128,"hls":0},
      {"stationuuid":"u3","name":"Ogg Only","url_resolved":"https://ogg.example/x","codec":"OGG","bitrate":96},
      {"stationuuid":"u4","name":"Lossless","url_resolved":"https://flac.example/x","codec":"FLAC","bitrate":0,"hls":0},
      {"stationuuid":"u5","name":"","url_resolved":"https://noname.example/x"},
      {"stationuuid":"u6","name":"Bad URL","url_resolved":"not a url"}
    ]
    """

    final class Recorder: Sendable {
        let requests = Mutex<[URLRequest]>([])
        var hosts: [String] { requests.withLock { $0.compactMap { $0.url?.host() } } }
    }

    func client(_ recorder: Recorder, servers: [String] = ["a.api.radio-browser.info", "b.api.radio-browser.info"],
                failing: Set<String> = [], status: Int = 200, body: String = stationsJSON) -> RadioBrowserClient {
        RadioBrowserClient(userAgent: "Lowtide/9.9", transport: { request in
            recorder.requests.withLock { $0.append(request) }
            if failing.contains(request.url!.host()!) { throw URLError(.cannotConnectToHost) }
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (Data(body.utf8), response)
        }, resolver: { servers })
    }

    @Test func decodesStationsAndDropsWhatCantPlay() async throws {
        let stations = try await client(Recorder()).search(RadioQuery(name: "tide"))
        // u2 is the same stream as u1, u3 is Ogg, u5 has no name, u6 no URL.
        #expect(stations.map(\.uuid) == ["u1", "u4"])
        let tide = try #require(stations.first)
        #expect(tide.name == "Tide FM")
        #expect(tide.streamURL.absoluteString == "https://tide.example/live")
        #expect(tide.tags == ["jazz", "ambient", "chill"])
        #expect(tide.tagLine == "Jazz · Ambient · Chill")
        #expect(tide.qualityLabel == "AAC 320")
        #expect(stations[1].qualityLabel == "FLAC")
        #expect(stations[1].isLossless)
    }

    @Test func buildsSearchQueries() throws {
        let items = RadioQuery(name: "jazz fm", tag: "Jazz", countryCode: "us", codec: "FLAC", bitrateMin: 256).queryItems
        let query = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        #expect(query == [
            "name": "jazz fm", "tag": "Jazz", "tagExact": "true", "countrycode": "US", "codec": "FLAC",
            "bitrateMin": "256", "order": "clickcount", "reverse": "true", "hidebroken": "true", "limit": "40",
        ])
        let byName = RadioQuery(name: "  ", order: .name, limit: 10).queryItems.map(\.name)
        #expect(!byName.contains("name"))
        #expect(RadioQuery(order: .name).queryItems.first { $0.name == "reverse" }?.value == "false")
    }

    @Test func sendsUserAgentOverHTTPS() async throws {
        let recorder = Recorder()
        _ = try await client(recorder, servers: ["a.api.radio-browser.info"]).topClicked(limit: 5)
        let request = try #require(recorder.requests.withLock { $0.first })
        #expect(request.url?.absoluteString == "https://a.api.radio-browser.info/json/stations/topclick/5?hidebroken=true")
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "Lowtide/9.9")
    }

    @Test func failsOverToAnotherMirror() async throws {
        let recorder = Recorder()
        let servers = ["a.api.radio-browser.info", "b.api.radio-browser.info", "c.api.radio-browser.info"]
        let radio = client(recorder, servers: servers, failing: ["a.api.radio-browser.info", "b.api.radio-browser.info"])
        let stations = try await radio.search(RadioQuery())
        #expect(!stations.isEmpty)
        #expect(Set(recorder.hosts).contains("c.api.radio-browser.info"))
        // The mirror that worked serves the next request first.
        #expect(await radio.currentServer == "c.api.radio-browser.info")
    }

    @Test func givesUpAfterThreeMirrors() async {
        let recorder = Recorder()
        let servers = (1...5).map { "s\($0).api.radio-browser.info" }
        let radio = client(recorder, servers: servers, failing: Set(servers))
        await #expect(throws: URLError.self) { try await radio.search(RadioQuery()) }
        #expect(recorder.hosts.count == 3)
    }

    @Test func serverErrorsFailOverButBadRequestsDont() async {
        let recorder = Recorder()
        await #expect(throws: RadioBrowserError.http(503)) { try await client(recorder, status: 503).search(RadioQuery()) }
        #expect(recorder.hosts.count == 2)
        let second = Recorder()
        await #expect(throws: RadioBrowserError.http(400)) { try await client(second, status: 400).search(RadioQuery()) }
        #expect(second.hosts.count == 1)
    }

    @Test func fallsBackWhenDNSFindsNothing() async throws {
        let recorder = Recorder()
        _ = try await client(recorder, servers: []).topVoted()
        #expect(RadioBrowserClient.fallbackServers.contains(try #require(recorder.hosts.first)))
    }

    @Test func decodesTagsAndCountsClicks() async throws {
        let recorder = Recorder()
        let tags = try await client(recorder, body: #"[{"name":"pop","stationcount":900},{"name":"","stationcount":3}]"#).tags()
        #expect(tags == [RadioTag(name: "pop", stationcount: 900)])
        await client(recorder, body: "{}").countClick(uuid: "u1")
        #expect(recorder.requests.withLock { $0.last?.url?.path() } == "/json/url/u1")
    }

    @Test func rejectsGarbage() async {
        await #expect(throws: RadioBrowserError.badResponse) { try await client(Recorder(), body: "<html>").search(RadioQuery()) }
    }
}

struct RadioStationTests {
    @Test func qualityLabels() {
        func label(_ codec: String?, _ bitrate: Int?) -> String? {
            RadioStation(name: "x", streamURL: URL(string: "https://x")!, codec: codec, bitrate: bitrate).qualityLabel
        }
        #expect(label("FLAC", 1411) == "FLAC")
        #expect(label("aac", 320) == "AAC 320")
        #expect(label("MP3", 0) == "MP3")
        #expect(label("UNKNOWN", 128) == "128 kbps")
        #expect(label(nil, nil) == nil)
    }

    @Test func streamKeyIgnoresSchemeAndSlash() {
        #expect(RadioStation.key(URL(string: "http://Radio.example/live/")!) == RadioStation.key(URL(string: "https://radio.example/live")!))
    }

    @Test func plainHTTPStreamsTryHTTPSFirst() {
        let plain = RadioStation(name: "x", streamURL: URL(string: "http://radio.example:80/aac-128?x=1")!)
        #expect(plain.streamCandidates.map(\.absoluteString) == ["https://radio.example/aac-128?x=1", "http://radio.example:80/aac-128?x=1"])
        let secure = RadioStation(name: "x", streamURL: URL(string: "https://radio.example/live")!)
        #expect(secure.streamCandidates == [secure.streamURL])
    }

    @Test func savedStationTakesDirectoryDetails() {
        let saved = RadioStation(serverID: "7", name: "My Tide", streamURL: URL(string: "http://tide.example/live")!)
        let directory = RadioStation(uuid: "u1", name: "Tide FM", streamURL: URL(string: "https://tide.example/live/")!,
                                     favicon: URL(string: "https://tide.example/i.png"), tags: ["jazz"], codec: "AAC", bitrate: 320)
        let merged = saved.merging(details: directory)
        #expect(merged.serverID == "7")
        #expect(merged.uuid == "u1")
        #expect(merged.name == "My Tide")
        #expect(merged.streamURL == saved.streamURL)
        #expect(merged.qualityLabel == "AAC 320")
        #expect(saved.merging(details: nil) == saved)
    }

    @Test func parsesStreamTitles() {
        #expect(StreamTitle(icy: "Shore - Low Tide") == StreamTitle(title: "Low Tide", artist: "Shore"))
        #expect(StreamTitle(icy: "'Jean-Michel Jarre - Oxygène 4'") == StreamTitle(title: "Oxygène 4", artist: "Jean-Michel Jarre"))
        #expect(StreamTitle(icy: "Morning Show") == StreamTitle(title: "Morning Show", artist: nil))
        #expect(StreamTitle(icy: " - ") == nil)
        #expect(StreamTitle(icy: "") == nil)
        #expect(StreamTitle(icy: "Unknown") == nil)
    }
}

/// Subsonic internet radio calls against canned server replies.
@Suite(.serialized)
struct SubsonicRadioTests {
    final class Stub: URLProtocol {
        nonisolated(unsafe) static var reply = ""
        nonisolated(unsafe) static var seen: [URL] = []
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            Self.seen.append(request.url!)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                                cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(Self.reply.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    func client(reply: String) -> SubsonicClient {
        Stub.reply = reply
        Stub.seen = []
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Stub.self]
        return SubsonicClient(account: ServerAccount(url: URL(string: "https://music.example.com")!, username: "demo", password: "sesame"),
                              session: URLSession(configuration: config))
    }

    func query(_ url: URL?) -> [String: String] {
        let items = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
        return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
    }

    @Test func listsSavedStations() async throws {
        let api = client(reply: """
        {"subsonic-response":{"status":"ok","internetRadioStations":{"internetRadioStation":[
          {"id":"1","name":"Tide FM","streamUrl":"https://tide.example/live","homePageUrl":"https://tide.example"},
          {"id":"2","name":"Broken","streamUrl":"nope"}]}}}
        """)
        let saved = try await api.internetRadioStations()
        #expect(saved.map(\.id) == ["1", "2"])
        #expect(saved.compactMap(\.station).map(\.serverID) == ["1"])
        #expect(Stub.seen.first?.path() == "/rest/getInternetRadioStations")
    }

    @Test func emptyListDecodes() async throws {
        let api = client(reply: #"{"subsonic-response":{"status":"ok","internetRadioStations":{}}}"#)
        #expect(try await api.internetRadioStations().isEmpty)
    }

    @Test func createUpdateDeleteSendTheRightParameters() async throws {
        let ok = #"{"subsonic-response":{"status":"ok"}}"#
        let stream = URL(string: "https://tide.example/live?x=1&y=2")!
        try await client(reply: ok).createInternetRadioStation(name: "Tide FM", streamURL: stream, homepage: URL(string: "https://tide.example"))
        var sent = query(Stub.seen.first)
        #expect(Stub.seen.first?.path() == "/rest/createInternetRadioStation")
        #expect(sent["streamUrl"] == stream.absoluteString)
        #expect(sent["name"] == "Tide FM")
        #expect(sent["homepageUrl"] == "https://tide.example")

        try await client(reply: ok).updateInternetRadioStation(id: "9", name: "Tide", streamURL: stream, homepage: nil)
        sent = query(Stub.seen.first)
        #expect(Stub.seen.first?.path() == "/rest/updateInternetRadioStation")
        #expect(sent["id"] == "9")
        #expect(sent["homepageUrl"] == nil)

        try await client(reply: ok).deleteInternetRadioStation(id: "9")
        #expect(Stub.seen.first?.path() == "/rest/deleteInternetRadioStation")
        #expect(query(Stub.seen.first)["id"] == "9")
    }

    @Test func notAuthorizedIsRecognized() async {
        let api = client(reply: #"{"subsonic-response":{"status":"failed","error":{"code":50,"message":"User not authorized"}}}"#)
        do {
            try await api.createInternetRadioStation(name: "x", streamURL: URL(string: "https://x")!, homepage: nil)
            Issue.record("expected an error")
        } catch let error as SubsonicError {
            #expect(error.isNotAuthorized)
        } catch {
            Issue.record("unexpected \(error)")
        }
        #expect(!SubsonicError.server(code: 70, message: "").isNotAuthorized)
    }
}

/// ICY in-band metadata, from canned stream bytes.
struct IcyMetadataTests {
    /// `metaInt` bytes of "audio", then a length byte and a padded metadata block, repeated.
    static func stream(metaInt: Int, blocks: [String]) -> [UInt8] {
        var bytes = [UInt8]()
        for text in blocks {
            bytes += [UInt8](repeating: 0xFF, count: metaInt)
            var block = Array(text.utf8)
            let length = (block.count + 15) / 16
            block += [UInt8](repeating: 0, count: length * 16 - block.count)
            bytes.append(UInt8(length))
            bytes += block
        }
        return bytes
    }

    struct Bytes: AsyncSequence {
        typealias Element = UInt8
        let bytes: [UInt8]
        struct Iterator: AsyncIteratorProtocol {
            var inner: IndexingIterator<[UInt8]>
            mutating func next() async -> UInt8? { inner.next() }
        }
        func makeAsyncIterator() -> Iterator { Iterator(inner: bytes.makeIterator()) }
    }

    @Test func readsTheFirstTitle() async throws {
        let data = Self.stream(metaInt: 32, blocks: ["StreamTitle='Shore - Low Tide';StreamUrl='';"])
        #expect(try await IcyMetadata.firstTitle(in: Bytes(bytes: data), metaInt: 32) == "Shore - Low Tide")
    }

    @Test func skipsEmptyBlocksBetweenChanges() async throws {
        let data = Self.stream(metaInt: 8, blocks: ["", "", "StreamTitle='Moon\\'s Song';"])
        #expect(try await IcyMetadata.firstTitle(in: Bytes(bytes: data), metaInt: 8) == "Moon\\'s Song")
    }

    @Test func keepsApostrophesInsideTitles() {
        #expect(IcyMetadata.streamTitle(in: Array("StreamTitle='Don't Stop - Tide';StreamUrl='x';".utf8)) == "Don't Stop - Tide")
        #expect(IcyMetadata.streamTitle(in: Array("StreamUrl='x';".utf8)) == nil)
    }

    @Test func givesUpOnShortOrOddStreams() async throws {
        #expect(try await IcyMetadata.firstTitle(in: Bytes(bytes: [1, 2, 3]), metaInt: 32) == nil)
        #expect(try await IcyMetadata.firstTitle(in: Bytes(bytes: []), metaInt: 0) == nil)
        let silent = Self.stream(metaInt: 4, blocks: ["", "", "", "StreamTitle='Late';"])
        #expect(try await IcyMetadata.firstTitle(in: Bytes(bytes: silent), metaInt: 4) == nil)
    }

    @Test func readsLatin1Titles() {
        var block = Array("StreamTitle='Caf".utf8)
        block += [0xE9] // é in ISO-8859-1
        block += Array("';".utf8)
        #expect(IcyMetadata.streamTitle(in: block) == "Café")
    }
}

/// A stream host that refuses the title check (rate limiting) must not read as "no titles".
struct IcyRefusalTests {
    final class Refuse: URLProtocol {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 403, httpVersion: nil, headerFields: nil)!,
                                cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    @Test func refusalThrowsInsteadOfReturningNil() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Refuse.self]
        await #expect(throws: URLError.self) {
            _ = try await IcyMetadata.fetchTitle(from: URL(string: "https://stream.example/live")!,
                                                 session: URLSession(configuration: config), userAgent: "Lowtide/9.9")
        }
    }
}
