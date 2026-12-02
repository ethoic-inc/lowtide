import LowtideKit
import SwiftUI

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var results = SearchResults.empty
    @State private var searching = false

    var body: some View {
        List {
            if let artists = results.artist, !artists.isEmpty {
                Section("Artists") {
                    ForEach(artists) { artist in
                        NavigationLink(value: artist) {
                            HStack(spacing: 12) {
                                CoverArt(id: artist.coverArt, size: 120, cornerRadius: 22).frame(width: 44)
                                Text(artist.name)
                            }
                        }
                    }
                }
            }
            if let albums = results.album, !albums.isEmpty {
                Section("Albums") {
                    ForEach(albums) { album in
                        NavigationLink(value: album) {
                            HStack(spacing: 12) {
                                CoverArt(id: album.coverArt, size: 120, cornerRadius: 4).frame(width: 44)
                                VStack(alignment: .leading) {
                                    Text(album.name).lineLimit(1)
                                    Text(album.artist ?? "").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                        }
                    }
                }
            }
            if let songs = results.song, !songs.isEmpty {
                Section("Songs") {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                        Button { model.player.play(songs, startAt: index) } label: {
                            SongRow(song: song, showsArtwork: true)
                        }
                        .buttonStyle(.plain)
                        .songMenu(song)
                    }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if query.isEmpty {
                ContentUnavailableView("Search Your Library", systemImage: "magnifyingglass", description: Text("Artists, albums and songs on your server."))
            } else if results.isEmpty && !searching {
                ContentUnavailableView.search(text: query)
            }
        }
        .navigationTitle("Search")
        .searchable(text: $query, prompt: "Artists, albums, songs")
        .task(id: query) {
            // Wait for a pause in typing before asking the server.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let client = model.client else { return }
            searching = true
            defer { searching = false }
            if let found = try? await client.search(query), !Task.isCancelled {
                results = found
            }
        }
    }
}
