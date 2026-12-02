import LowtideKit
import SwiftUI

/// Hearted albums and songs, and the switch that keeps them all on the iPhone.
struct FavoritesView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmingRemove = false
    @State private var openAlbum: Album?

    var body: some View {
        let favorites = model.favorites
        let downloads = model.downloads
        List {
            Section {
                Toggle(isOn: Binding(
                    get: { downloads.keepFavorites },
                    set: { keep in
                        if keep { downloads.setKeepFavorites(true) } else { confirmingRemove = true }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Keep on This iPhone")
                        Text(statusText).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if downloads.keepFavorites {
                    Toggle("Download over Cellular", isOn: Binding(
                        get: { downloads.allowsCellular },
                        set: { downloads.allowsCellular = $0 }
                    ))
                }
            } footer: {
                Text("Every song you heart, and every song on an album you heart, plays without a signal.")
            }

            if !favorites.albums.isEmpty {
                Section("Albums") {
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 14) {
                            ForEach(favorites.albums) { album in
                                // A List row swallows NavigationLinks nested in a scroller, so tiles are buttons.
                                Button { openAlbum = album } label: { AlbumTile(album: album).frame(width: 140) }
                                    .buttonStyle(.plain)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.viewAligned)
                    .scrollIndicators(.hidden)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                }
            }

            if !favorites.songs.isEmpty {
                Section("Songs") {
                    ForEach(Array(favorites.songs.enumerated()), id: \.element.id) { index, song in
                        Button { model.player.play(favorites.songs, startAt: index) } label: {
                            SongRow(song: song, showsArtwork: true)
                        }
                        .buttonStyle(.plain)
                        .songMenu(song)
                    }
                }
            }
        }
        .overlay {
            if favorites.loaded, favorites.songs.isEmpty, favorites.albums.isEmpty {
                ContentUnavailableView(
                    "No Favorites Yet",
                    systemImage: "heart",
                    description: Text("Tap the heart on a song or album to keep it here.")
                )
            }
        }
        .navigationTitle("Favorites")
        .navigationDestination(item: $openAlbum) { AlbumView(album: $0) }
        .refreshable { await model.refresh() }
        .task { await model.refresh() }
        .confirmationDialog("Remove downloaded favorites?", isPresented: $confirmingRemove, titleVisibility: .visible) {
            Button("Remove Downloads", role: .destructive) { downloads.setKeepFavorites(false) }
        } message: {
            Text("Your hearts stay. The songs will need a connection to play.")
        }
    }

    private var statusText: String {
        let downloads = model.downloads
        guard downloads.keepFavorites else { return "Off" }
        switch downloads.status {
        case .checking:
            return "Checking favorites…"
        case .downloading(let done, let total):
            return "Downloading \(done + 1) of \(total)"
        case .waiting(let reason):
            return reason
        case .idle:
            let count = downloads.manifest.files.count
            let songs = count == 1 ? "1 song" : "\(count) songs"
            let size = ByteCountFormatter.string(fromByteCount: downloads.bytesOnDevice, countStyle: .file)
            let failed = downloads.failedCount > 0 ? " · \(downloads.failedCount) couldn't download" : ""
            return count == 0 ? "Up to date" : "\(songs) · \(size)\(failed)"
        }
    }
}
