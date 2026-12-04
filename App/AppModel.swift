import LowtideKit
import Observation
import SwiftUI

/// App-wide state: who is signed in, the player, and artwork. One instance,
/// shared by the phone UI and the CarPlay scene.
@Observable
final class AppModel {
    static let shared = AppModel()

    private(set) var client: SubsonicClient?
    let player = AudioPlayer()
    let artwork = ArtworkCache()
    let favorites = Favorites()
    let downloads = Downloads()
    let radio = RadioPlayer()
    let radioLibrary = RadioLibrary()
    let radioArtwork = RadioArtwork()

    var isSignedIn: Bool { client != nil }

    private init() {
        player.artwork = artwork
        player.localFile = { [downloads] in downloads.file(for: $0) }
        favorites.onChange = { [downloads] in downloads.scheduleSync(after: 2) }
        // Radio: one player at a time, and plays are counted with the directory.
        player.liveStream = radio
        radio.artwork = radioArtwork
        radio.willStart = { [player] in if player.current != nil { player.stop() } }
        radio.countClick = { [directory = radioLibrary.directory] uuid in Task { await directory.countClick(uuid: uuid) } }
        if let account = AccountStore.load() {
            connect(account)
        }
    }

    /// Checks the address and password with the server, then remembers them.
    func signIn(address: String, username: String, password: String) async throws {
        guard let url = ServerAccount.normalizedURL(address) else {
            throw SignInError.badAddress
        }
        let account = ServerAccount(url: url, username: username.trimmingCharacters(in: .whitespaces), password: password)
        try await SubsonicClient(account: account).ping()
        AccountStore.save(account)
        connect(account)
        Task { await refresh() }
    }

    /// The signed-in client, for views that only appear while signed in.
    func api() throws -> SubsonicClient {
        guard let client else { throw SignInError.signedOut }
        return client
    }

    func signOut() {
        player.stop()
        radio.stop()
        radioLibrary.signOut()
        AccountStore.clear()
        client = nil
        artwork.client = nil
        player.client = nil
        favorites.client = nil
        favorites.clear()
        downloads.signOut()
    }

    /// On launch and each return to the app: catch up with hearts made elsewhere.
    func refresh() async {
        await favorites.refresh()
        await radioLibrary.refresh()
        favorites.showKept(songs: downloads.manifest.songs, albums: downloads.manifest.albums)
        downloads.scheduleSync()
    }

    private func connect(_ account: ServerAccount) {
        let client = SubsonicClient(account: account)
        self.client = client
        artwork.client = client
        player.client = client
        favorites.client = client
        downloads.client = client
        radioLibrary.client = client
    }
}

enum SignInError: LocalizedError {
    case badAddress, signedOut
    var errorDescription: String? {
        switch self {
        case .badAddress: "Enter the server's address, like music.example.com."
        case .signedOut: "Sign in to your music server first."
        }
    }
}

/// The public Navidrome demo, so anyone can try Lowtide without a server.
enum DemoServer {
    static let address = "https://demo.navidrome.org"
    static let username = "demo"
    static let password = "demo"
}
