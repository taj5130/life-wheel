import LifeWheelCore
import SwiftUI

/// The four tabs, straight away (no account); toasts float above them.
struct RootView: View {
    var body: some View {
        ZStack {
            Palette.bg.ignoresSafeArea()
            MainTabs()
        }
        .overlay(alignment: .bottom) { ToastOverlay() }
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
        .sheet(isPresented: $model.showData) { DataView() }
        .sheet(item: Binding(get: { model.areaPageId.map(OpenArea.init) }, set: { model.areaPageId = $0?.id })) { open in
            AreaPage(areaId: open.id)
        }
    }
}

/// The area whose page is open.
private struct OpenArea: Identifiable {
    let id: String
}

#Preview("Demo data") {
    RootView().environment(AppModel.preview())
}
