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
                        detail: [full.genre, full.year.map(String.init), songs.first.map(\.quality.tier).flatMap { $0 == .lossy ? nil : $0.rawValue }]
                            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "),
                        songs: songs
                    ) {
                        let isOn = model.favorites.contains(album)
                        CircleButton(label: isOn ? "Remove from Favorites" : "Favorite") { model.favorites.toggle(album) } icon: {
                            AnimatedHeart(isOn: isOn, size: 19, onColor: Theme.amberDeep, offColor: .accentColor)
                        }
                    }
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
                } footer: {
                    if !songs.isEmpty { SongsFooter(songs: songs) }
                }
            }
            .listStyle(.plain)
        } placeholder: {
            VStack {
                CollectionHeader(coverArt: album.coverArt, title: album.name, artistName: album.artist, openArtist: nil, detail: " ", songs: [])
                Spacer()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $openArtist) { ArtistView(artist: $0) }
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
                                     detail: songs.isEmpty ? "" : songsSummary(songs), songs: songs) {
                        CircleButton(label: "Add to Queue") { model.player.addToQueue(songs) } icon: {
                            Image(systemName: "text.line.last.and.arrowtriangle.forward")
                        }
                        .disabled(songs.isEmpty)
                    }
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
                CollectionHeader(coverArt: playlist.coverArt, title: playlist.name, artistName: nil, openArtist: nil, detail: " ", songs: [])
                Spacer()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Big art, title, artist, one quiet detail line, then shuffle, Play and one action in a row.
struct CollectionHeader<Action: View>: View {
    @Environment(AppModel.self) private var model
    let coverArt: String?
    let title: String
    let artistName: String?
    /// Set when the server knows the artist, so the name opens their page.
    let openArtist: (() -> Void)?
    let detail: String
    let songs: [Song]
    /// The round button on the right: the heart for an album, Add to Queue for a playlist.
    @ViewBuilder var action: () -> Action

    var body: some View {
        VStack(spacing: Theme.xs) {
            CoverArt(id: coverArt, size: 600, cornerRadius: Theme.card)
                .frame(maxWidth: 264)
                .shadow(color: Theme.night.opacity(0.3), radius: 22, y: 14)
                .rise(0)
                .padding(.vertical, Theme.m)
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
                Text(detail).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            HStack(spacing: Theme.l) {
                CircleButton(label: "Shuffle") { model.player.shuffle(songs) } icon: {
                    Image(systemName: "shuffle")
                }
                .disabled(songs.isEmpty)
                Button { model.player.play(songs) } label: {
                    Label("Play", systemImage: "play.fill")
                }
                .buttonStyle(.lowtidePrimary)
                .frame(maxWidth: 180)
                .disabled(songs.isEmpty)
                action()
            }
            .padding(.top, Theme.m)
        }
        .padding(.horizontal, Theme.l)
        .padding(.bottom, Theme.l)
        .frame(maxWidth: .infinity)
    }
}

extension CollectionHeader where Action == EmptyView {
    init(coverArt: String?, title: String, artistName: String?, openArtist: (() -> Void)?, detail: String, songs: [Song]) {
        self.init(coverArt: coverArt, title: title, artistName: artistName, openArtist: openArtist,
                  detail: detail, songs: songs) { EmptyView() }
    }
}

/// A round teal button beside Play.
struct CircleButton<Icon: View>: View {
    let label: String
    let action: () -> Void
    @ViewBuilder var icon: () -> Icon

    var body: some View {
        Button(action: action) {
            icon()
                .font(.body.weight(.semibold))
                .foregroundStyle(.tint)
                .frame(width: 50, height: 50)
                .background(.tint.opacity(0.1), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(label)
    }
}

/// "12 songs · 48 min" under an album's tracks.
private struct SongsFooter: View {
    let songs: [Song]

    var body: some View {
        Text(songsSummary(songs))
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Theme.s)
    }
}
