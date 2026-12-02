import LowtideKit
import SwiftUI

struct LibraryView: View {
    var body: some View {
        List {
            NavigationLink { PlaylistsView() } label: { Label("Playlists", systemImage: "music.note.list") }
            NavigationLink { ArtistsView() } label: { Label("Artists", systemImage: "music.mic") }
            NavigationLink { AlbumsGrid(title: "Albums", type: .alphabeticalByName) } label: { Label("Albums", systemImage: "square.stack") }
            NavigationLink { AlbumsGrid(title: "Favorites", type: .starred) } label: { Label("Favorites", systemImage: "star") }
            NavigationLink { AlbumsGrid(title: "Recently Added", type: .newest) } label: { Label("Recently Added", systemImage: "clock") }
        }
        .font(.title3)
        .navigationTitle("Library")
        .toolbar { AccountMenu() }
    }
}

/// All albums, loaded a page at a time as you scroll.
struct AlbumsGrid: View {
    @Environment(AppModel.self) private var model
    let title: String
    @State var type: AlbumListType
    @State private var albums: [Album] = []
    @State private var done = false
    @State private var loading = false

    private let pageSize = 60

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 18) {
                ForEach(albums) { album in
                    NavigationLink(value: album) { AlbumTile(album: album) }
                        .buttonStyle(.plain)
                        .onAppear { if album.id == albums.last?.id { Task { await loadMore() } } }
                }
            }
            .padding()
            if loading { ProgressView().padding() }
            if done && albums.isEmpty {
                ContentUnavailableView("No Albums", systemImage: "square.stack")
            }
        }
        .navigationTitle(title)
        .toolbar {
            if type != .starred && type != .newest {
                Menu {
                    Picker("Sort", selection: $type) {
                        Text("Title").tag(AlbumListType.alphabeticalByName)
                        Text("Artist").tag(AlbumListType.alphabeticalByArtist)
                        Text("Recently Added").tag(AlbumListType.newest)
                    }
                } label: { Image(systemName: "arrow.up.arrow.down") }
            }
        }
        .task(id: type) {
            albums = []
            done = false
            await loadMore()
        }
    }

    private func loadMore() async {
        guard !loading, !done, let client = model.client else { return }
        loading = true
        defer { loading = false }
        guard let page = try? await client.albumList(type, size: pageSize, offset: albums.count) else { return }
        albums += page
        done = page.count < pageSize
    }
}

struct ArtistsView: View {
    @Environment(AppModel.self) private var model
    @State private var filter = ""

    var body: some View {
        Loader(load: { try await model.api().artists() }) { artists in
            let shown = filter.isEmpty ? artists : artists.filter { $0.name.localizedCaseInsensitiveContains(filter) }
            List(shown) { artist in
                NavigationLink(value: artist) {
                    HStack(spacing: 12) {
                        CoverArt(id: artist.coverArt, size: 120, cornerRadius: 22).frame(width: 44)
                        VStack(alignment: .leading) {
                            Text(artist.name)
                            if let count = artist.albumCount {
                                Text(count == 1 ? "1 album" : "\(count) albums").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .searchable(text: $filter, prompt: "Filter artists")
        }
        .navigationTitle("Artists")
    }
}

struct ArtistView: View {
    @Environment(AppModel.self) private var model
    let artist: Artist

    var body: some View {
        Loader(load: { try await model.api().artist(id: artist.id)?.album ?? [] }) { albums in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 18) {
                    ForEach(albums.sorted { ($0.year ?? 0) > ($1.year ?? 0) }) { album in
                        NavigationLink(value: album) { AlbumTile(album: album) }.buttonStyle(.plain)
                    }
                }
                .padding()
            }
        }
        .navigationTitle(artist.name)
    }
}

struct PlaylistsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Loader(load: { try await model.api().playlists() }) { playlists in
            if playlists.isEmpty {
                ContentUnavailableView("No Playlists", systemImage: "music.note.list", description: Text("Playlists you make on your server show up here."))
            } else {
                List(playlists) { playlist in
                    NavigationLink(value: playlist) {
                        HStack(spacing: 12) {
                            CoverArt(id: playlist.coverArt, size: 120, cornerRadius: 6).frame(width: 52)
                            VStack(alignment: .leading) {
                                Text(playlist.name)
                                if let count = playlist.songCount {
                                    Text(count == 1 ? "1 song" : "\(count) songs").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("Playlists")
    }
}
