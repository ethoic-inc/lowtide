import LowtideKit
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model

    struct Shelves {
        var newest: [Album] = []
        var recent: [Album] = []
        var frequent: [Album] = []
        var random: [Album] = []
        var isEmpty: Bool { newest.isEmpty && recent.isEmpty && frequent.isEmpty && random.isEmpty }
    }

    var body: some View {
        Loader(load: load) { shelves in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.xl) {
                    ShuffleAllCard()
                        .padding(.horizontal, Theme.l)
                    if shelves.isEmpty {
                        ContentUnavailableView("No Music Yet", systemImage: "music.note",
                                               description: Text("Albums on your server show up here once it finishes scanning."))
                    }
                    shelf("Recently Added", shelves.newest, type: .newest)
                    shelf("Recently Played", shelves.recent, type: .recent)
                    shelf("Most Played", shelves.frequent, type: .frequent)
                    shelf("Something Different", shelves.random, type: .random)
                }
                .padding(.vertical, Theme.l)
            }
        } placeholder: {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.xl) {
                    ShuffleAllCard().padding(.horizontal, Theme.l)
                    let fake = (0..<6).map { Album(id: "p\($0)", name: "Album name", artist: "Artist") }
                    shelf("Recently Added", fake, type: .newest)
                    shelf("Recently Played", fake, type: .recent)
                }
                .padding(.vertical, Theme.l)
            }
        }
        .navigationTitle("Home")
        .toolbar { AccountMenu() }
    }

    private func load() async throws -> Shelves {
        let client = try model.api()
        async let newest = client.albumList(.newest, size: 20)
        async let recent = client.albumList(.recent, size: 20)
        async let frequent = client.albumList(.frequent, size: 20)
        async let random = client.albumList(.random, size: 20)
        return try await Shelves(newest: newest, recent: recent, frequent: frequent, random: random)
    }

    @ViewBuilder
    private func shelf(_ title: String, _ albums: [Album], type: AlbumListType) -> some View {
        if !albums.isEmpty {
            VStack(alignment: .leading, spacing: Theme.m) {
                SectionHeader(title: title) { AlbumsGrid(title: title, type: type) }
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: Theme.m) {
                        ForEach(albums) { album in
                            NavigationLink(value: album) {
                                AlbumTile(album: album).frame(width: 140)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, Theme.l)
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
            }
        }
    }
}

/// One tap to start a shuffled mix of the whole library.
struct ShuffleAllCard: View {
    @Environment(AppModel.self) private var model
    @State private var working = false

    var body: some View {
        Button {
            Task {
                working = true
                defer { working = false }
                if let songs = try? await model.api().randomSongs(size: 100), !songs.isEmpty {
                    model.player.play(songs)
                }
            }
        } label: {
            HStack(spacing: Theme.m) {
                ZStack {
                    Circle().fill(Theme.amber)
                    if working {
                        ProgressView().tint(Theme.night)
                    } else {
                        Image(systemName: "shuffle").font(.headline).foregroundStyle(Theme.night)
                    }
                }
                .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Shuffle Everything").font(.headline)
                    Text("A random mix from your library").font(.subheadline).foregroundStyle(Theme.moonlight.opacity(0.75))
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.moonlight)
            .padding(Theme.m)
            .background(LinearGradient(colors: [Theme.shallows, Theme.sea], startPoint: .leading, endPoint: .trailing),
                        in: .rect(cornerRadius: Theme.card))
        }
        .buttonStyle(.plain)
        .disabled(working)
        .accessibilityLabel("Shuffle Everything")
        .accessibilityHint("Plays a random mix from your library")
    }
}

struct AccountMenu: ToolbarContent {
    @Environment(AppModel.self) private var model

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if let account = model.client?.account {
                    Section("\(account.username) on \(account.url.host() ?? "server")") {}
                }
                Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                    model.signOut()
                }
            } label: {
                Image(systemName: "person.crop.circle")
            }
            .accessibilityLabel("Account")
        }
    }
}
