import SwiftUI

@main
struct LabApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .task { await model.start() }
                .onChange(of: phase) { _, now in
                    if now == .active { model.refreshPhotos() } else { model.pause() }
                }
        }
    }
}
