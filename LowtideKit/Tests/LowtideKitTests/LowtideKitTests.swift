import Foundation
import Testing
@testable import LowtideKit

struct ClientTests {
    let account = ServerAccount(url: URL(string: "https://music.example.com")!, username: "demo", password: "sesame")

    @Test func tokenMatchesSubsonicSpec() {
        // Example from the Subsonic API docs: password "sesame", salt "c19b2d".
        #expect(SubsonicClient.token(password: "sesame", salt: "c19b2d") == "26719a1196d2a940705a59634eb18eab")
    }

    @Test func urlCarriesTokenAuthNotPassword() throws {
        let client = SubsonicClient(account: account, makeSalt: { "c19b2d" })
        let url = client.url("ping")
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let query = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        #expect(url.path() == "/rest/ping")
        #expect(query["u"] == "demo")
        #expect(query["t"] == "26719a1196d2a940705a59634eb18eab")
        #expect(query["s"] == "c19b2d")
        #expect(query["f"] == "json")
        #expect(query["c"] == "Lowtide")
        #expect(query["p"] == nil)
        #expect(!url.absoluteString.contains("sesame"))
    }

    @Test func streamAsksForTheOriginalFile() {
        let url = SubsonicClient(account: account).streamURL(songID: "42")
        #expect(url.absoluteString.contains("format=raw"))
        #expect(url.absoluteString.contains("id=42"))
        let converted = SubsonicClient(account: account).streamURL(songID: "42", transcodeTo: "mp3")
        #expect(converted.absoluteString.contains("format=mp3"))
        #expect(converted.absoluteString.contains("maxBitRate=320"))
    }

    @Test func favoritesUseTheRightIDs() throws {
        let client = SubsonicClient(account: account)
        #expect(client.downloadURL(songID: "42").path() == "/rest/download")
        #expect(StarTarget.song("s1").queryItem == URLQueryItem(name: "id", value: "s1"))
        #expect(StarTarget.album("a1").queryItem == URLQueryItem(name: "albumId", value: "a1"))
    }

    @Test func decodesStarred() throws {
        let json = """
        {"subsonic-response":{"status":"ok","starred2":{
          "song":[{"id":"s9","title":"Nine","starred":"2026-12-01T10:00:00Z"}],
          "album":[{"id":"a1","name":"Tides"}]}}}
        """
        let starred = try #require(try SubsonicClient.decode(Starred.self, from: Data(json.utf8), key: "starred2"))
        #expect(starred.songs.map(\.id) == ["s9"])
        #expect(starred.albums.map(\.id) == ["a1"])
        let empty = #"{"subsonic-response":{"status":"ok","starred2":{}}}"#
        #expect(try SubsonicClient.decode(Starred.self, from: Data(empty.utf8), key: "starred2")?.songs.isEmpty == true)
    }

    @Test func offlinePlanKeepsEachSongOnce() {
        let album = Album(id: "a1", name: "Tides", song: [
            Song(id: "s2", title: "Two", track: 2), Song(id: "s1", title: "One", track: 1),
        ])
        let wanted = OfflinePlan.songs(favorites: [Song(id: "s2", title: "Two"), Song(id: "s9", title: "Nine")], albums: [album])
        #expect(wanted.map(\.id) == ["s1", "s2", "s9"])
        #expect(OfflinePlan.removals(onDevice: ["s1", "s7"], wanted: wanted) == ["s7"])
    }

    @Test func normalizesServerAddresses() {
        #expect(ServerAccount.normalizedURL("music.example.com")?.absoluteString == "https://music.example.com")
        #expect(ServerAccount.normalizedURL(" http://10.0.0.5:4533/ ")?.absoluteString == "http://10.0.0.5:4533")
        #expect(ServerAccount.normalizedURL("ftp://x") == nil)
        #expect(ServerAccount.normalizedURL("") == nil)
    }

    @Test func decodesAlbumAndSortsTracks() throws {
        let json = """
        {"subsonic-response":{"status":"ok","version":"1.16.1","album":{
          "id":"a1","name":"Tides","artist":"Shore","songCount":3,
          "song":[
            {"id":"s3","title":"Three","track":1,"discNumber":2,"suffix":"flac","bitDepth":24,"samplingRate":96000},
            {"id":"s2","title":"Two","track":2,"discNumber":1,"suffix":"mp3","bitRate":320},
            {"id":"s1","title":"One","track":1,"discNumber":1}
          ]}}}
        """
        let album = try #require(try SubsonicClient.decode(Album.self, from: Data(json.utf8), key: "album"))
        #expect(album.name == "Tides")
        #expect(album.songs.map(\.id) == ["s1", "s2", "s3"])
        #expect(album.songs[2].quality.label == "Hi-Res Lossless · 24-bit/96 kHz")
        #expect(album.songs[1].quality.label == "Compressed · 320 kbps")
    }

    @Test func surfacesServerErrors() {
        let json = #"{"subsonic-response":{"status":"failed","error":{"code":40,"message":"Wrong username or password"}}}"#
        #expect(throws: SubsonicError.server(code: 40, message: "Wrong username or password")) {
            _ = try SubsonicClient.decode(Album.self, from: Data(json.utf8), key: "album")
        }
        #expect(throws: SubsonicError.badResponse) {
            _ = try SubsonicClient.decode(Album.self, from: Data("<html>".utf8), key: "album")
        }
    }
}

struct QualityTests {
    @Test func cdQualityFlacIsLossless() {
        let song = Song(id: "1", title: "x", suffix: "flac", bitDepth: 16, samplingRate: 44_100)
        #expect(song.quality.tier == .lossless)
        #expect(song.quality.detail == "16-bit/44.1 kHz")
    }

    @Test func alacInsideM4AIsLossless() {
        let song = Song(id: "1", title: "x", suffix: "m4a", contentType: "audio/alac", bitDepth: 24, samplingRate: 48_000)
        #expect(song.quality.tier == .hiResLossless)
        #expect(song.quality.format == "ALAC")
    }

    @Test func aacInsideM4AIsCompressed() {
        let song = Song(id: "1", title: "x", suffix: "m4a", contentType: "audio/mp4", bitRate: 256)
        #expect(song.quality.tier == .lossy)
    }
}

struct QueueTests {
    func songs(_ n: Int) -> [Song] { (1...n).map { Song(id: "\($0)", title: "Song \($0)") } }

    @Test func playsThroughAndStops() {
        var queue = PlayQueue(songs: songs(2))
        #expect(queue.upNext?.id == "2")
        let r1 = queue.advanceAfterFinish()
        #expect(r1)
        #expect(queue.current?.id == "2")
        #expect(queue.upNext == nil)
        let r2 = queue.advanceAfterFinish()
        #expect(!r2)
    }

    @Test func repeatAllWraps() {
        var queue = PlayQueue(songs: songs(2), startAt: 1)
        queue.repeatMode = .all
        #expect(queue.upNext?.id == "1")
        let r3 = queue.advanceAfterFinish()
        #expect(r3)
        #expect(queue.current?.id == "1")
        let r4 = queue.skipBack()
        #expect(r4)
        #expect(queue.current?.id == "2")
    }

    @Test func repeatOneRepeatsButNextStillSkips() {
        var queue = PlayQueue(songs: songs(3))
        queue.repeatMode = .one
        #expect(queue.upNext?.id == "1")
        queue.advanceAfterFinish()
        #expect(queue.current?.id == "1")
        queue.skipForward()
        #expect(queue.current?.id == "2")
    }

    @Test func shuffleKeepsCurrentAndRestoresOrder() {
        var queue = PlayQueue(songs: songs(10), startAt: 4)
        var rng = SeededGenerator(seed: 7)
        queue.setShuffle(true, using: &rng)
        #expect(queue.current?.id == "5")
        #expect(queue.index == 0)
        #expect(Set(queue.songs.map(\.id)) == Set(songs(10).map(\.id)))
        queue.skipForward()
        let playing = queue.current
        queue.setShuffle(false, using: &rng)
        #expect(queue.current == playing)
        #expect(queue.songs.map(\.id) == songs(10).map(\.id))
    }

    @Test func playNextInsertsAfterCurrent() {
        var queue = PlayQueue(songs: songs(3))
        queue.playNext(Song(id: "x", title: "X"))
        #expect(queue.upNext?.id == "x")
    }
}

struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

struct PlaybackRuleTests {
    @Test func upcomingFollowsRepeatRules() {
        let songs = (1...4).map { Song(id: "\($0)", title: "Song \($0)") }
        var queue = PlayQueue(songs: songs, startAt: 2)
        #expect(queue.upcoming(2).map(\.id) == ["4"])
        queue.repeatMode = .all
        #expect(queue.upcoming(2).map(\.id) == ["4", "1"])
        queue.repeatMode = .one
        #expect(queue.upcoming(2).map(\.id) == ["3"])
        #expect(PlayQueue(songs: [songs[0]]).upcoming(2).isEmpty)
    }

    @Test func retryWaitDoublesAndCaps() {
        let policy = RetryPolicy(firstDelay: .milliseconds(500), maxDelay: .seconds(4))
        #expect(policy.delay(beforeRetry: 1) == .milliseconds(500))
        #expect(policy.delay(beforeRetry: 2) == .seconds(1))
        #expect(policy.delay(beforeRetry: 3) == .seconds(2))
        #expect(policy.delay(beforeRetry: 9) == .seconds(4))
    }

    @Test func retriesNetworkTroubleNotMissingSongs() {
        #expect(RetryPolicy.isRetryable(URLError(.networkConnectionLost)))
        #expect(RetryPolicy.isRetryable(URLError(.timedOut)))
        #expect(RetryPolicy.isRetryable(SubsonicError.http(503)))
        #expect(!RetryPolicy.isRetryable(SubsonicError.http(404)))
        #expect(!RetryPolicy.isRetryable(URLError(.cancelled)))
        #expect(!RetryPolicy.isRetryable(URLError(.userAuthenticationRequired)))
    }

    @Test func outputReadoutSaysWhenTheDeviceResamples() {
        let native = OutputMatch(fileRate: 96_000, deviceRate: 96_000)
        #expect(native.isNative)
        #expect(native.label == "Plays at 96 kHz, untouched")
        let resampled = OutputMatch(fileRate: 96_000, deviceRate: 48_000)
        #expect(!resampled.isNative)
        #expect(resampled.label == "Device plays at 48 kHz")
        #expect(OutputMatch.kilohertz(44_100) == "44.1")
        #expect(OutputMatch.kilohertz(176_400) == "176.4")
    }
}
