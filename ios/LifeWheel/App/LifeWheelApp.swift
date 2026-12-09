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
                // Email links (confirm sign-up, reset password) come back as lifewheel://auth-callback?code=…
                .onOpenURL { url in
                    Task { await model.handleOpenURL(url) }
                }
        }
    }
}
