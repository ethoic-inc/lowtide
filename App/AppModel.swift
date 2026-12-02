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

    var isSignedIn: Bool { client != nil }

    private init() {
        player.artwork = artwork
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
    }

    /// The signed-in client, for views that only appear while signed in.
    func api() throws -> SubsonicClient {
        guard let client else { throw SignInError.signedOut }
        return client
    }

    func signOut() {
        player.stop()
        AccountStore.clear()
        client = nil
        artwork.client = nil
        player.client = nil
    }

    private func connect(_ account: ServerAccount) {
        let client = SubsonicClient(account: account)
        self.client = client
        artwork.client = client
        player.client = client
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
