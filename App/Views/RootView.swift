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
        // Radio hook: a playing station gets its own mini player and Now Playing.
        .modifier(MiniPlayerAccessory(isPlaying: model.player.current != nil || model.radio.isActive) {
            Group {
                if model.radio.isActive { RadioMiniPlayer() } else { MiniPlayer() }
            }
                .contentShape(.rect)
                .onTapGesture { if model.player.current != nil || model.radio.isActive { showingNowPlaying = true } }
        })
        .sheet(isPresented: $showingNowPlaying) {
            if model.radio.isActive { RadioNowPlayingView() } else { NowPlayingView() }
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

/// The mini player above the tab bar, hidden while nothing is queued where the
/// system allows it (iOS 26.1); on 26.0 it offers Shuffle Everything instead.
private struct MiniPlayerAccessory<Accessory: View>: ViewModifier {
    let isPlaying: Bool
    @ViewBuilder let accessory: () -> Accessory

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: isPlaying, content: accessory)
        } else {
            content.tabViewBottomAccessory(content: accessory)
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
