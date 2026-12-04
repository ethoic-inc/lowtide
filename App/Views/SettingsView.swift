import SwiftUI

/// Account and downloads, opened from the person icon.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingRemove = false

    var body: some View {
        let downloads = model.downloads
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: Binding(
                        get: { downloads.keepFavorites },
                        set: { keep in
                            if keep { downloads.setKeepFavorites(true) } else { confirmingRemove = true }
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Download Favorites")
                            if downloads.keepFavorites {
                                Text(downloads.summary).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if downloads.keepFavorites, case .downloading(let done, let total) = downloads.status, total > 0 {
                        ProgressView(value: Double(done), total: Double(total))
                            .accessibilityLabel("Downloading favorites")
                    }
                    Toggle("Download over Cellular", isOn: Binding(
                        get: { downloads.allowsCellular },
                        set: { downloads.allowsCellular = $0 }
                    ))
                    .disabled(!downloads.keepFavorites)
                } header: {
                    Text("Downloads")
                } footer: {
                    Text("Songs and albums you heart are saved to this iPhone, so they play without a signal.")
                }
                .tint(Color.accentColor)

                if let account = model.client?.account {
                    Section("Account") {
                        LabeledContent("Server", value: account.url.host() ?? "")
                        LabeledContent("User", value: account.username)
                        Button("Sign Out", role: .destructive) {
                            dismiss()
                            model.signOut()
                        }
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Remove downloaded favorites?", isPresented: $confirmingRemove, titleVisibility: .visible) {
                Button("Remove Downloads", role: .destructive) { downloads.setKeepFavorites(false) }
            } message: {
                Text("Your hearts stay. The songs will need a connection to play.")
            }
        }
    }
}
