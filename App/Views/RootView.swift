import LowtideKit
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.isSignedIn {
                MainTabs()
            } else {
                SignInView()
            }
        }
        .task {
            #if DEBUG
            // Screenshots and UI checks: `-LowtideDemoSignIn` signs in to the public demo.
            if ProcessInfo.processInfo.arguments.contains("-LowtideDemoSignIn"), !model.isSignedIn {
                try? await model.signIn(address: DemoServer.address, username: DemoServer.username, password: DemoServer.password)
            }
            #endif
        }
    }
}

struct MainTabs: View {
    @Environment(AppModel.self) private var model
    @State private var showingNowPlaying = false

    var body: some View {
        TabView {
            Tab("Home", systemImage: "water.waves") {
                NavigationStack { HomeView().musicDestinations() }
            }
            Tab("Library", systemImage: "square.stack") {
                NavigationStack { LibraryView().musicDestinations() }
            }
            Tab(role: .search) {
                NavigationStack { SearchView().musicDestinations() }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory {
            MiniPlayer()
                .contentShape(.rect)
                .onTapGesture { showingNowPlaying = true }
        }
        .sheet(isPresented: $showingNowPlaying) {
            NowPlayingView()
        }
        .alert("Heart Not Saved", isPresented: Binding(
            get: { model.favorites.errorMessage != nil },
            set: { if !$0 { model.favorites.errorMessage = nil } }
        )) {
            Button("OK") {}
        } message: {
            Text(model.favorites.errorMessage ?? "")
        }
    }
}

extension View {
    /// Album, artist and playlist pages, reachable from any tab.
    func musicDestinations() -> some View {
        navigationDestination(for: Album.self) { AlbumView(album: $0) }
            .navigationDestination(for: Artist.self) { ArtistView(artist: $0) }
            .navigationDestination(for: Playlist.self) { PlaylistView(playlist: $0) }
    }
}
