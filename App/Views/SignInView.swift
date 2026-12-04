import LowtideKit
import SwiftUI

/// First run: the moon over the water, three fields, one amber button.
struct SignInView: View {
    @Environment(AppModel.self) private var model
    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @State private var working: Target?
    @State private var error: String?
    @FocusState private var focus: Field?

    private enum Field { case address, username, password }
    private enum Target { case own, demo }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.xl) {
                VStack(spacing: Theme.m) {
                    MoonMark(size: 88, animating: working != nil)
                        .padding(.bottom, Theme.s)
                    Text("Lowtide")
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text("Your music, from your own server, in full quality.")
                        .font(.title3)
                        .foregroundStyle(Theme.moonlight.opacity(0.8))
                        .multilineTextAlignment(.center)
                }
                .padding(.top, Theme.xxl)

                VStack(spacing: 0) {
                    field("Server address", systemImage: "server.rack") {
                        TextField("", text: $address, prompt: prompt("music.example.com"))
                            .textContentType(.URL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focus, equals: .address)
                            .submitLabel(.next)
                            .onSubmit { focus = .username }
                    }
                    Divider().overlay(Theme.moonlight.opacity(0.12))
                    field("Username", systemImage: "person") {
                        TextField("", text: $username, prompt: prompt("Username"))
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focus, equals: .username)
                            .submitLabel(.next)
                            .onSubmit { focus = .password }
                    }
                    Divider().overlay(Theme.moonlight.opacity(0.12))
                    field("Password", systemImage: "lock") {
                        SecureField("", text: $password, prompt: prompt("Password"))
                            .textContentType(.password)
                            .focused($focus, equals: .password)
                            .submitLabel(.go)
                            .onSubmit { if canSignIn { Task { await signIn(.own) } } }
                    }
                }
                .background(Theme.moonlight.opacity(0.08), in: .rect(cornerRadius: Theme.card, style: .continuous))

                if let error {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.subheadline)
                        .foregroundStyle(Theme.amber)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(.opacity)
                }

                VStack(spacing: Theme.m) {
                    Button { Task { await signIn(.own) } } label: {
                        spinnerLabel("Sign In", busy: working == .own, tint: Theme.night)
                    }
                    .buttonStyle(.lowtidePrimary)
                    .disabled(!canSignIn || working != nil)

                    Button { Task { await signIn(.demo) } } label: {
                        spinnerLabel("Try the Public Demo", busy: working == .demo, tint: Theme.moonlight)
                    }
                    .buttonStyle(.lowtideSecondary)
                    .tint(Theme.moonlight)
                    .disabled(working != nil)
                }

                Label("Your password stays on this iPhone. Lowtide sends your server a one-time token instead.",
                      systemImage: "lock.shield")
                    .font(.footnote)
                    .foregroundStyle(Theme.moonlight.opacity(0.7))
                    .padding(.top, Theme.s)
            }
            .padding(.horizontal, Theme.xl)
            .padding(.bottom, Theme.xxl)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .foregroundStyle(Theme.moonlight)
        .tint(Theme.amber)
        .background(Theme.nightGradient.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .animation(.easeOut(duration: 0.2), value: error)
    }

    private var canSignIn: Bool { !address.isEmpty && !username.isEmpty }

    private func prompt(_ text: String) -> Text {
        Text(text).foregroundStyle(Theme.moonlight.opacity(0.45))
    }

    private func field<Content: View>(_ label: String, systemImage: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: Theme.m) {
            Image(systemName: systemImage)
                .foregroundStyle(Theme.moonlight.opacity(0.6))
                .frame(width: 24)
                .accessibilityHidden(true)
            content()
                .accessibilityLabel(label)
        }
        .padding(.horizontal, Theme.l)
        .frame(minHeight: 52)
    }

    private func spinnerLabel(_ title: String, busy: Bool, tint: Color) -> some View {
        ZStack {
            Text(title).opacity(busy ? 0 : 1)
            if busy { ProgressView().tint(tint) }
        }
    }

    private func signIn(_ target: Target) async {
        focus = nil
        working = target
        error = nil
        defer { working = nil }
        do {
            switch target {
            case .own: try await model.signIn(address: address, username: username, password: password)
            case .demo: try await model.signIn(address: DemoServer.address, username: DemoServer.username, password: DemoServer.password)
            }
        } catch {
            self.error = Self.friendly(error)
        }
    }

    /// Plain words for the usual first-run mistakes.
    static func friendly(_ error: Error) -> String {
        if let code = (error as? URLError)?.code {
            switch code {
            case .cannotFindHost, .unsupportedURL, .badURL:
                return "Couldn't find that server. Check the address."
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                return "You're offline. Connect to Wi-Fi or cellular and try again."
            case .timedOut, .cannotConnectToHost:
                return "The server didn't answer. Is it running and reachable from this iPhone?"
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate:
                return "The server's security certificate isn't trusted."
            default: break
            }
        }
        return error.localizedDescription
    }
}
