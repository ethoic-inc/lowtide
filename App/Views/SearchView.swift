import LowtideKit
import SwiftUI

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var results = SearchResults.empty
    @State private var searching = false
    @State private var focused = false

    var body: some View {
        List {
            if let artists = results.artist, !artists.isEmpty {
                Section {
                    ForEach(artists.prefix(5)) { artist in
                        NavigationLink(value: artist) {
                            ArtworkRow(coverArt: artist.coverArt, title: artist.name, subtitle: albumCount(artist.albumCount), round: true)
                        }
                    }
                } header: { sectionTitle("Artists") }
            }
            if let albums = results.album, !albums.isEmpty {
                Section {
                    ForEach(albums) { album in
                        NavigationLink(value: album) {
                            ArtworkRow(coverArt: album.coverArt, title: album.name,
                                       subtitle: [album.artist, album.year.map(String.init)].compactMap { $0 }.joined(separator: " · "))
                        }
                    }
                } header: { sectionTitle("Albums") }
            }
            if let songs = results.song, !songs.isEmpty {
                Section {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                        Button { model.player.play(songs, startAt: index) } label: {
                            SongRow(song: song, showsArtwork: true)
                        }
                        .buttonStyle(.plain)
                        .songMenu(song)
                    }
                } header: { sectionTitle("Songs") }
            }
        }
        .listStyle(.plain)
        .overlay {
            if query.isEmpty {
                ContentUnavailableView("Search Your Library", systemImage: "magnifyingglass",
                                       description: Text("Artists, albums and songs on your server."))
            } else if results.isEmpty {
                if searching {
                    ProgressView().controlSize(.large)
                        .accessibilityLabel("Searching")
                } else {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
        .navigationTitle("Search")
        .searchable(text: $query, isPresented: $focused, prompt: "Artists, albums, songs")
        .onAppear {
            // Opening the Search tab means typing: put the cursor in the field.
            if query.isEmpty { Task { try? await Task.sleep(for: .milliseconds(250)); focused = true } }
        }
        .task(id: query) {
            guard !query.trimmingCharacters(in: .whitespaces).isEmpty else {
                results = .empty
                searching = false
                return
            }
            // Searching from the first keystroke, so "No Results" never flashes
            // during the pause before the server is asked.
            searching = true
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let client = model.client else { return }
            let found = try? await client.search(query)
            guard !Task.isCancelled else { return }
            results = found ?? .empty
            searching = false
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.title3.bold()).foregroundStyle(.primary).textCase(nil)
    }
}
