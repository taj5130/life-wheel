import SwiftUI

@main
@MainActor
struct LifeWheelApp: App {
    @State private var model = AppModel(backend: AppConfig.makeBackend())

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(Palette.pet)
                .task { model.start() }
        }
    }
}
