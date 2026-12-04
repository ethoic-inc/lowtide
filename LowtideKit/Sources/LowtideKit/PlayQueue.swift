import Foundation

/// The list of songs to play and where we are in it. A plain value type so the
/// rules (shuffle, repeat, previous) are tested without audio.
public struct PlayQueue: Equatable, Sendable {
    public enum Repeat: String, Sendable, CaseIterable { case off, all, one }

    /// Songs in play order (already shuffled when shuffle is on).
    public private(set) var songs: [Song] = []
    public private(set) var index: Int = 0
    public private(set) var isShuffled = false
    public var repeatMode: Repeat = .off
    /// The order before shuffling, so turning shuffle off restores it.
    private var original: [Song] = []

    public init() {}

    public init(songs: [Song], startAt: Int = 0) {
        self.songs = songs
        self.original = songs
        self.index = songs.indices.contains(startAt) ? startAt : 0
    }

    public var current: Song? { songs.indices.contains(index) ? songs[index] : nil }
    public var isEmpty: Bool { songs.isEmpty }

    /// What plays after the current song ends on its own.
    public var upNext: Song? {
        guard !songs.isEmpty else { return nil }
        if repeatMode == .one { return current }
        if index + 1 < songs.count { return songs[index + 1] }
        return repeatMode == .all ? songs.first : nil
    }

    /// The next `count` songs that will play on their own, for prefetching.
    public func upcoming(_ count: Int) -> [Song] {
        var copy = self
        var songs: [Song] = []
        while songs.count < count, copy.advanceAfterFinish(), let song = copy.current {
            if songs.contains(song) || song == current && repeatMode != .one { break }
            songs.append(song)
        }
        return songs
    }

    /// The current song ended by itself. Returns false at the end of the queue.
    @discardableResult
    public mutating func advanceAfterFinish() -> Bool {
        guard !songs.isEmpty else { return false }
        if repeatMode == .one { return true }
        return skipForward()
    }

    /// The person pressed Next. Repeat-one doesn't trap them on one song.
    @discardableResult
    public mutating func skipForward() -> Bool {
        guard !songs.isEmpty else { return false }
        if index + 1 < songs.count { index += 1; return true }
        if repeatMode != .off { index = 0; return true }
        return false
    }

    /// The person pressed Previous. Returns false when already at the start.
    @discardableResult
    public mutating func skipBack() -> Bool {
        guard !songs.isEmpty else { return false }
        if index > 0 { index -= 1; return true }
        if repeatMode == .all { index = songs.count - 1; return true }
        return false
    }

    public mutating func jump(to newIndex: Int) {
        if songs.indices.contains(newIndex) { index = newIndex }
    }

    /// Shuffles everything after the current song; the current song keeps playing.
    public mutating func setShuffle<G: RandomNumberGenerator>(_ on: Bool, using generator: inout G) {
        guard on != isShuffled else { return }
        isShuffled = on
        guard let now = current else { return }
        if on {
            var rest = songs
            rest.remove(at: index)
            rest.shuffle(using: &generator)
            songs = [now] + rest
            index = 0
        } else {
            songs = original
            index = original.firstIndex(of: now) ?? 0
        }
    }

    public mutating func setShuffle(_ on: Bool) {
        var generator = SystemRandomNumberGenerator()
        setShuffle(on, using: &generator)
    }

    public mutating func playNext(_ song: Song) {
        let at = songs.isEmpty ? 0 : index + 1
        songs.insert(song, at: at)
        original.append(song)
    }

    public mutating func append(_ newSongs: [Song]) {
        songs.append(contentsOf: newSongs)
        original.append(contentsOf: newSongs)
    }
}
