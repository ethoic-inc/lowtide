import LowtideKit
import SwiftUI

struct SignInView: View {
    @Environment(AppModel.self) private var model
    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @State private var working = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 12) {
                        Image(systemName: "water.waves")
                            .font(.system(size: 44, weight: .semibold))
                            .foregroundStyle(.tint)
                        Text("Your music, from your own server.")
                            .font(.title3.weight(.semibold))
                            .multilineTextAlignment(.center)
                        Text("Lowtide plays your library from Navidrome or any OpenSubsonic server, in full quality.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .listRowBackground(Color.clear)

                Section("Server") {
                    TextField("Address, like music.example.com", text: $address)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Username", text: $username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                }

                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }

                Section {
                    Button {
                        Task { await signIn(address, username, password) }
                    } label: {
                        HStack {
                            Text("Sign In")
                            if working { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(working || address.isEmpty || username.isEmpty)

                    Button("Try the Public Demo") {
                        Task { await signIn(DemoServer.address, DemoServer.username, DemoServer.password) }
                    }
                    .disabled(working)
                } footer: {
                    Text("Your password stays on this iPhone. Lowtide sends the server a one-time token, not the password.")
                }
            }
            .navigationTitle("Lowtide")
        }
    }

    private func signIn(_ address: String, _ username: String, _ password: String) async {
        working = true
        error = nil
        defer { working = false }
        do {
            try await model.signIn(address: address, username: username, password: password)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
