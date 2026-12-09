import LifeWheelCore
import SwiftUI

/// Sign-in when signed out, the four tabs when signed in; toasts float above both.
struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        ZStack {
            Palette.bg.ignoresSafeArea()
            switch model.auth {
            case .loading:
                ProgressView()
                    .accessibilityLabel("Loading")
            case .signedOut:
                SignInView()
            case .signedIn:
                MainTabs()
            }
        }
        .overlay(alignment: .bottom) { ToastOverlay() }
        .sheet(isPresented: $model.needsNewPassword) { NewPasswordSheet() }
    }
}

struct MainTabs: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            WheelTab()
                .tabItem { Label("Wheel", systemImage: "chart.pie") }
                .tag(AppTab.wheel)
            CheckInTab()
                .tabItem { Label("Check-in", systemImage: "square.and.pencil") }
                .tag(AppTab.checkIn)
            HistoryTab()
                .tabItem { Label("History", systemImage: "clock.arrow.circlepath") }
                .tag(AppTab.history)
            AreasTab()
                .tabItem { Label("Areas", systemImage: "list.bullet.indent") }
                .tag(AppTab.areas)
        }
        .sheet(isPresented: $model.showAccount) { AccountSheet() }
    }
}

#Preview("Signed in (demo)") {
    RootView().environment(AppModel.preview())
}
