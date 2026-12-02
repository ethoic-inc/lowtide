import LowtideKit
import SwiftUI

struct AlbumView: View {
    @Environment(AppModel.self) private var model
    let album: Album

    var body: some View {
        Loader(load: { try await loadAlbum() }) { full in
            let songs = full.songs
            List {
                Section {
                    CollectionHeader(
                        coverArt: full.coverArt,
                        title: full.name,
                        subtitle: full.artist,
                        detail: [full.genre, full.year.map(String.init)].compactMap { $0 }.joined(separator: " · "),
                        quality: songs.first?.quality,
                        songs: songs
                    )
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets())
                }
                Section {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                        Button { model.player.play(songs, startAt: index) } label: {
                            SongRow(song: song, number: song.track ?? index + 1)
                        }
                        .buttonStyle(.plain)
                        .songMenu(song)
                    }
                } footer: {
                    Text(summary(songs))
                }
            }
            .listStyle(.plain)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            let isOn = model.favorites.contains(album)
            HeartButton(isOn: isOn) { model.favorites.toggle(album) }
                .tint(isOn ? Color.accentColor : .primary)
        }
    }

    /// From the server, or from the iPhone when the album is kept and there's no signal.
    private func loadAlbum() async throws -> Album {
        do {
            return try await model.api().album(id: album.id) ?? album
        } catch {
            if let kept = model.downloads.album(id: album.id) { return kept }
            throw error
        }
    }
}

struct PlaylistView: View {
    @Environment(AppModel.self) private var model
    let playlist: Playlist

    var body: some View {
        Loader(load: { try await model.api().playlist(id: playlist.id) ?? playlist }) { full in
            let songs = full.entry ?? []
            List {
                Section {
                    CollectionHeader(coverArt: full.coverArt, title: full.name, subtitle: nil, detail: "", quality: nil, songs: songs)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets())
                }
                Section {
                    ForEach(Array(songs.enumerated()), id: \.offset) { index, song in
                        Button { model.player.play(songs, startAt: index) } label: {
                            SongRow(song: song, showsArtwork: true)
                        }
                        .buttonStyle(.plain)
                        .songMenu(song)
                    }
                } footer: {
                    Text(summary(songs))
                }
            }
            .listStyle(.plain)
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

private func summary(_ songs: [Song]) -> String {
    let minutes = songs.reduce(0) { $0 + ($1.duration ?? 0) } / 60
    let count = songs.count == 1 ? "1 song" : "\(songs.count) songs"
    return minutes >= 60 ? "\(count), \(minutes / 60) hr \(minutes % 60) min" : "\(count), \(minutes) min"
}

/// Big art, title, and the Play / Shuffle buttons at the top of an album or playlist.
struct CollectionHeader: View {
    @Environment(AppModel.self) private var model
    let coverArt: String?
    let title: String
    let subtitle: String?
    let detail: String
    let quality: AudioQuality?
    let songs: [Song]

    var body: some View {
        VStack(spacing: 10) {
            CoverArt(id: coverArt, size: 600, cornerRadius: 12)
                .frame(maxWidth: 260)
                .shadow(color: .black.opacity(0.2), radius: 16, y: 8)
                .padding(.top, 8)
            Text(title).font(.title2.bold()).multilineTextAlignment(.center)
            if let subtitle { Text(subtitle).font(.title3).foregroundStyle(.tint) }
            if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
            if let quality { QualityBadge(quality: quality) }
            HStack(spacing: 12) {
                Button { model.player.play(songs) } label: {
                    Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                Button { model.player.shuffle(songs) } label: {
                    Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .font(.headline)
            .disabled(songs.isEmpty)
            .padding(.top, 4)
        }
        .padding(.horizontal)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
    }
}
