import LowtideKit
import SwiftUI

struct AlbumView: View {
    @Environment(AppModel.self) private var model
    let album: Album
    @State private var openArtist: Artist?

    var body: some View {
        Loader(load: { try await loadAlbum() }) { full in
            let songs = full.songs
            List {
                Section {
                    CollectionHeader(
                        coverArt: full.coverArt,
                        title: full.name,
                        artistName: full.artist,
                        openArtist: full.artistId.map { id in { openArtist = Artist(id: id, name: full.artist ?? "") } },
                        detail: [full.year.map(String.init), full.genre, songs.isEmpty ? nil : songsSummary(songs)]
                            .compactMap { $0 }.joined(separator: " · "),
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
                        .buttonStyle(.row)
                        .songMenu(song)
                    }
                }
            }
            .listStyle(.plain)
        } placeholder: {
            VStack {
                CollectionHeader(coverArt: album.coverArt, title: album.name, artistName: album.artist, openArtist: nil, detail: " ", quality: nil, songs: [])
                Spacer()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $openArtist) { ArtistView(artist: $0) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                let isOn = model.favorites.contains(album)
                FavoriteButton(isOn: isOn, size: 19, onColor: Theme.amberDeep) { model.favorites.toggle(album) }
            }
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
                    CollectionHeader(coverArt: full.coverArt, title: full.name, artistName: nil, openArtist: nil,
                                     detail: songs.isEmpty ? "" : songsSummary(songs), quality: nil, songs: songs)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets())
                }
                Section {
                    if songs.isEmpty {
                        ContentUnavailableView("Empty Playlist", systemImage: "music.note.list",
                                               description: Text("Songs you add on your server show up here."))
                            .listRowSeparator(.hidden)
                    }
                    ForEach(Array(songs.enumerated()), id: \.offset) { index, song in
                        Button { model.player.play(songs, startAt: index) } label: {
                            SongRow(song: song, showsArtwork: true)
                        }
                        .buttonStyle(.row)
                        .songMenu(song)
                    }
                }
            }
            .listStyle(.plain)
        } placeholder: {
            VStack {
                CollectionHeader(coverArt: playlist.coverArt, title: playlist.name, artistName: nil, openArtist: nil, detail: " ", quality: nil, songs: [])
                Spacer()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Big art, title, artist and the Play / Shuffle buttons at the top of an album or playlist.
struct CollectionHeader: View {
    @Environment(AppModel.self) private var model
    let coverArt: String?
    let title: String
    let artistName: String?
    /// Set when the server knows the artist, so the name opens their page.
    let openArtist: (() -> Void)?
    let detail: String
    let quality: AudioQuality?
    let songs: [Song]

    var body: some View {
        VStack(spacing: Theme.s) {
            CoverArt(id: coverArt, size: 600, cornerRadius: Theme.card)
                .frame(maxWidth: 264)
                .shadow(color: Theme.night.opacity(0.3), radius: 22, y: 14)
                .rise(0)
                .padding(.top, Theme.s)
                .padding(.bottom, Theme.s)
            Text(title)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            if let openArtist, let artistName {
                Button(action: openArtist) {
                    HStack(spacing: 2) {
                        Text(artistName)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    }
                    .font(.title3.weight(.medium))
                }
                .buttonStyle(.pressable)
                .foregroundStyle(.tint)
                .accessibilityHint("Opens the artist")
            } else if let artistName {
                Text(artistName).font(.title3).foregroundStyle(.secondary)
            }
            if !detail.isEmpty {
                Text(detail).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            if let quality { QualityBadge(quality: quality) }
            HStack(spacing: Theme.m) {
                Button { model.player.play(songs) } label: {
                    Label("Play", systemImage: "play.fill")
                }
                .buttonStyle(.lowtidePrimary)
                Button { model.player.shuffle(songs) } label: {
                    Label("Shuffle", systemImage: "shuffle")
                }
                .buttonStyle(.lowtideSecondary)
            }
            .disabled(songs.isEmpty)
            .padding(.top, Theme.m)
        }
        .padding(.horizontal, Theme.l)
        .padding(.bottom, Theme.l)
        .frame(maxWidth: .infinity)
    }
}
