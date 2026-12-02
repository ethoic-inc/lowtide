import LowtideKit
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model

    struct Shelves {
        var newest: [Album] = []
        var recent: [Album] = []
        var frequent: [Album] = []
        var random: [Album] = []
    }

    var body: some View {
        Loader(load: load) { shelves in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    ShuffleAllCard()
                        .padding(.horizontal)
                    shelf("Recently Added", shelves.newest)
                    shelf("Recently Played", shelves.recent)
                    shelf("Most Played", shelves.frequent)
                    shelf("Something Different", shelves.random)
                }
                .padding(.vertical)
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
    private func shelf(_ title: String, _ albums: [Album]) -> some View {
        if !albums.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.title2.bold()).padding(.horizontal)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(albums) { album in
                            NavigationLink(value: album) {
                                AlbumTile(album: album).frame(width: 150)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal)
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
            HStack(spacing: 14) {
                Image(systemName: working ? "hourglass" : "shuffle")
                    .font(.title2.weight(.semibold))
                    .frame(width: 48, height: 48)
                    .background(.white.opacity(0.18), in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Shuffle Everything").font(.headline)
                    Text("A random mix from your whole library").font(.subheadline).opacity(0.85)
                }
                Spacer()
            }
            .foregroundStyle(.white)
            .padding()
            .background(
                LinearGradient(colors: [Color.accentColor, Color(red: 0.05, green: 0.2, blue: 0.3)], startPoint: .topLeading, endPoint: .bottomTrailing),
                in: .rect(cornerRadius: 16)
            )
        }
        .buttonStyle(.plain)
        .disabled(working)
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
        }
    }
}
