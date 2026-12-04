import LowtideKit
import SwiftUI

struct LibraryView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            Section {
                category("Playlists", "music.note.list") { PlaylistsView() }
                category("Artists", "music.mic") { ArtistsView() }
                category("Albums", "square.stack.fill") { AlbumsGrid(title: "Albums", type: .alphabeticalByName) }
                category("Favorites", "heart.fill", warm: true) { FavoritesView() }
                // Radio hook: internet radio lives in App/Radio/.
                category("Radio", "dot.radiowaves.left.and.right") { RadioView() }
            }
            if model.downloads.keepFavorites {
                Section {
                    NavigationLink { FavoritesView() } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("On This iPhone")
                                Text(model.downloads.summary).font(.subheadline).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "arrow.down.circle.fill").foregroundStyle(.tint)
                        }
                    }
                }
            }
            Section {
                RecentlyAddedGrid()
                    .listRowInsets(EdgeInsets(top: Theme.s, leading: Theme.l, bottom: Theme.l, trailing: Theme.l))
                    .listRowSeparator(.hidden)
            } header: {
                SectionHeader(title: "Recently Added") { AlbumsGrid(title: "Recently Added", type: .newest) }
                    .foregroundStyle(.primary)
                    .textCase(nil)
                    .padding(.horizontal, -Theme.l)
            }
        }
        .navigationTitle("Library")
        .toolbar { AccountMenu() }
    }

    /// A filled tile icon, like Settings: teal, or amber for Favorites.
    private func category<Destination: View>(_ title: String, _ icon: String, warm: Bool = false, @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink { destination() } label: {
            Label {
                Text(title).font(.body.weight(.medium))
            } icon: {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(warm ? Theme.night : Theme.moonlight)
                    .frame(width: 32, height: 32)
                    .background(warm ? AnyShapeStyle(Theme.amberFill) : AnyShapeStyle(Theme.seaFill),
                                in: .rect(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
                    }
            }
        }
        .padding(.vertical, 2)
    }
}

/// A few new albums under the menu, so Library isn't a half-empty list.
private struct RecentlyAddedGrid: View {
    @Environment(AppModel.self) private var model
    @State private var albums: [Album] = []
    @State private var openAlbum: Album?

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: Theme.m)], spacing: Theme.l) {
            ForEach(albums) { album in
                // A List row swallows nested NavigationLinks, so tiles are buttons.
                Button { openAlbum = album } label: { AlbumTile(album: album) }.buttonStyle(.pressable)
            }
        }
        .frame(minHeight: albums.isEmpty ? 120 : 0)
        .navigationDestination(item: $openAlbum) { AlbumView(album: $0) }
        .task { if albums.isEmpty { albums = (try? await model.api().albumList(.newest, size: 6)) ?? [] } }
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
    @State private var error: Error?

    private let pageSize = 60

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: Theme.m)], spacing: Theme.l) {
                ForEach(albums) { album in
                    NavigationLink(value: album) { AlbumTile(album: album) }.buttonStyle(.pressable)
                        .onAppear { if album.id == albums.last?.id { Task { await loadMore() } } }
                }
            }
            .padding(Theme.l)
            if loading && !albums.isEmpty { ProgressView().padding() }
        }
        .overlay {
            if albums.isEmpty {
                if let error {
                    ProblemView(error: error) { Task { await reload() } }
                } else if done {
                    ContentUnavailableView("No Albums", systemImage: "square.stack",
                                           description: Text("Albums show up here once your server finds them."))
                } else {
                    LoadingView()
                }
            }
        }
        .navigationTitle(title)
        .toolbar {
            if type != .starred && type != .newest && type != .recent && type != .frequent && type != .random {
                Menu {
                    Picker("Sort", selection: $type) {
                        Text("Title").tag(AlbumListType.alphabeticalByName)
                        Text("Artist").tag(AlbumListType.alphabeticalByArtist)
                        Text("Recently Added").tag(AlbumListType.newest)
                    }
                } label: { Image(systemName: "arrow.up.arrow.down") }
                .accessibilityLabel("Sort")
            }
        }
        .refreshable { await reload() }
        .task(id: type) { await reload() }
    }

    private func reload() async {
        albums = []
        done = false
        error = nil
        await loadMore()
    }

    private func loadMore() async {
        guard !loading, !done, let client = model.client else { return }
        loading = true
        defer { loading = false }
        do {
            let page = try await client.albumList(type, size: pageSize, offset: albums.count)
            albums += page
            done = page.count < pageSize
        } catch is CancellationError {
        } catch {
            if albums.isEmpty { self.error = error }
        }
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
                    ArtworkRow(coverArt: artist.coverArt, title: artist.name, subtitle: albumCount(artist.albumCount), round: true)
                }
            }
            .listStyle(.plain)
            .searchable(text: $filter, prompt: "Filter artists")
            .overlay {
                if artists.isEmpty {
                    ContentUnavailableView("No Artists", systemImage: "music.mic")
                } else if shown.isEmpty {
                    ContentUnavailableView.search(text: filter)
                }
            }
        }
        .navigationTitle("Artists")
    }
}

func albumCount(_ count: Int?) -> String? {
    count.map { $0 == 1 ? "1 album" : "\($0) albums" }
}

struct ArtistView: View {
    @Environment(AppModel.self) private var model
    let artist: Artist

    var body: some View {
        Loader(load: { try await model.api().artist(id: artist.id)?.album ?? [] }) { albums in
            ScrollView {
                VStack(spacing: Theme.l) {
                    CoverArt(id: artist.coverArt ?? albums.first?.coverArt, size: 300, cornerRadius: 70)
                        .frame(width: 140)
                        .shadow(color: Theme.night.opacity(0.2), radius: 12, y: 6)
                    VStack(spacing: Theme.xs) {
                        Text(artist.name).font(.title2.bold()).multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                        if let count = albumCount(albums.count) {
                            Text(count).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    ArtistShuffleButton(albums: albums)
                        .frame(maxWidth: 240)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: Theme.m)], spacing: Theme.l) {
                        ForEach(albums.sorted { ($0.year ?? 0) > ($1.year ?? 0) }) { album in
                            NavigationLink(value: album) { AlbumTile(album: album) }.buttonStyle(.pressable)
                        }
                    }
                    .padding(.top, Theme.s)
                }
                .padding(Theme.l)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Shuffles every song across an artist's albums.
private struct ArtistShuffleButton: View {
    @Environment(AppModel.self) private var model
    let albums: [Album]
    @State private var working = false

    var body: some View {
        Button {
            Task {
                working = true
                defer { working = false }
                let client = try? model.api()
                var songs: [Song] = []
                for album in albums.prefix(20) {
                    songs += (try? await client?.album(id: album.id))?.songs ?? []
                }
                if !songs.isEmpty { model.player.shuffle(songs) }
            }
        } label: {
            ZStack {
                Label("Shuffle", systemImage: "shuffle").opacity(working ? 0 : 1)
                if working { ProgressView().tint(Theme.night) }
            }
        }
        .buttonStyle(.lowtidePrimary)
        .disabled(albums.isEmpty || working)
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
                        ArtworkRow(coverArt: playlist.coverArt, title: playlist.name,
                                   subtitle: playlist.songCount.map { $0 == 1 ? "1 song" : "\($0) songs" })
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("Playlists")
    }
}
