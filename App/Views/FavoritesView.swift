import LowtideKit
import SwiftUI

/// Hearted albums and songs. Settings decides whether they're kept on the iPhone.
struct FavoritesView: View {
    @Environment(AppModel.self) private var model
    @State private var openAlbum: Album?

    var body: some View {
        let favorites = model.favorites
        let isEmpty = favorites.songs.isEmpty && favorites.albums.isEmpty
        List {
            if !favorites.songs.isEmpty {
                HStack(spacing: Theme.m) {
                    Button { model.player.play(favorites.songs) } label: { Label("Play", systemImage: "play.fill") }
                        .buttonStyle(.lowtidePrimary)
                    Button { model.player.shuffle(favorites.songs) } label: { Label("Shuffle", systemImage: "shuffle") }
                        .buttonStyle(.lowtideSecondary)
                }
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: Theme.s, leading: Theme.l, bottom: Theme.s, trailing: Theme.l))
            }

            if !favorites.albums.isEmpty {
                Section {
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: Theme.m) {
                            ForEach(favorites.albums) { album in
                                // A List row swallows NavigationLinks nested in a scroller, so tiles are buttons.
                                Button { openAlbum = album } label: { AlbumTile(album: album).frame(width: 140) }.buttonStyle(.pressable)
                            }
                        }
                        .scrollTargetLayout()
                        .padding(.horizontal, Theme.l)
                    }
                    .scrollTargetBehavior(.viewAligned)
                    .scrollIndicators(.hidden)
                    .listRowInsets(EdgeInsets(top: Theme.s, leading: 0, bottom: Theme.s, trailing: 0))
                    .listRowSeparator(.hidden)
                } header: { sectionTitle("Albums") }
            }

            if !favorites.songs.isEmpty {
                Section {
                    ForEach(Array(favorites.songs.enumerated()), id: \.element.id) { index, song in
                        Button { model.player.play(favorites.songs, startAt: index) } label: {
                            SongRow(song: song, showsArtwork: true, showsHeart: false)
                        }
                        .buttonStyle(.row)
                        .songMenu(song)
                    }
                } header: { sectionTitle("Songs") }
            }
        }
        .listStyle(.plain)
        .overlay {
            if favorites.loaded, isEmpty {
                ContentUnavailableView(
                    "No Favorites Yet",
                    systemImage: "heart",
                    description: Text("Tap the heart on a song or album to keep it here. Long-press an album to heart it from anywhere.")
                )
            } else if !favorites.loaded, isEmpty {
                LoadingView()
            }
        }
        .navigationTitle("Favorites")
        .navigationDestination(item: $openAlbum) { AlbumView(album: $0) }
        .refreshable { await model.refresh() }
        .task { await model.refresh() }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.title3.bold()).foregroundStyle(.primary).textCase(nil)
    }
}

extension Downloads {
    /// "128 songs · 1.2 GB", or what it's doing right now.
    var summary: String {
        switch status {
        case .checking:
            return "Checking favorites…"
        case .downloading(let done, let total):
            return "Downloading \(min(done + 1, total)) of \(total)"
        case .waiting(let reason):
            return reason
        case .idle:
            let count = manifest.files.count
            let songs = count == 1 ? "1 song" : "\(count) songs"
            let size = ByteCountFormatter.string(fromByteCount: bytesOnDevice, countStyle: .file)
            let failed = failedCount > 0 ? " · \(failedCount) couldn't download" : ""
            return count == 0 ? "Up to date" : "\(songs) · \(size)\(failed)"
        }
    }
}
