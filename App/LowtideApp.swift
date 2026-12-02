import SwiftUI

@main
struct LowtideApp: App {
    @State private var model = AppModel.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active, model.isSignedIn { Task { await model.refresh() } }
                }
        }
    }
}
