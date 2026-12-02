import LowtideKit
import Observation

/// Hearted songs and albums. The server keeps them, so a heart on the iPhone
/// shows up in CarPlay, the web player and every other app on the same server.
@Observable
final class Favorites {
    var client: SubsonicClient?
    /// Called after a heart reaches the server, so downloads can follow.
    @ObservationIgnored var onChange: () -> Void = {}

    private(set) var songs: [Song] = []
    private(set) var albums: [Album] = []
    private(set) var songIDs: Set<String> = []
    private(set) var albumIDs: Set<String> = []
    private(set) var loaded = false
    var errorMessage: String?

    func contains(_ song: Song) -> Bool { songIDs.contains(song.id) }
    func contains(_ album: Album) -> Bool { albumIDs.contains(album.id) }

    func refresh() async {
        guard let client else { return }
        do {
            let starred = try await client.starred()
            set(songs: starred.songs, albums: starred.albums)
            loaded = true
        } catch {}
    }

    /// Offline, show what's kept on the device until the server answers.
    func showKept(songs: [Song], albums: [Album]) {
        guard !loaded else { return }
        set(songs: songs, albums: albums)
    }

    func toggle(_ song: Song) {
        let starring = !contains(song)
        let before = (songs, songIDs)
        if starring { songs.insert(song, at: 0); songIDs.insert(song.id) } else { songs.removeAll { $0.id == song.id }; songIDs.remove(song.id) }
        send(starring, .song(song.id)) { [weak self] in self?.songs = before.0; self?.songIDs = before.1 }
    }

    func toggle(_ album: Album) {
        let starring = !contains(album)
        let before = (albums, albumIDs)
        if starring { albums.insert(album, at: 0); albumIDs.insert(album.id) } else { albums.removeAll { $0.id == album.id }; albumIDs.remove(album.id) }
        send(starring, .album(album.id)) { [weak self] in self?.albums = before.0; self?.albumIDs = before.1 }
    }

    func clear() {
        set(songs: [], albums: [])
        loaded = false
    }

    private func send(_ starring: Bool, _ target: StarTarget, revert: @escaping () -> Void) {
        guard let client else { revert(); return }
        Task {
            do {
                try await client.setStarred(starring, target)
                onChange()
            } catch {
                revert()
                errorMessage = "Couldn't reach your server, so that heart didn't save."
            }
        }
    }

    private func set(songs: [Song], albums: [Album]) {
        self.songs = songs
        self.albums = albums
        songIDs = Set(songs.map(\.id))
        albumIDs = Set(albums.map(\.id))
    }
}
