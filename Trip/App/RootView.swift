import SwiftUI

struct RootView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.selectedTab) {
            Tab("Harita", systemImage: "map.fill", value: AppTab.map) {
                MapScreen()
            }
            Tab("Geziler", systemImage: "suitcase.fill", value: AppTab.trips) {
                TripListScreen()
            }
            Tab("İstatistik", systemImage: "chart.pie.fill", value: AppTab.stats) {
                StatsScreen()
            }
            Tab("Ayarlar", systemImage: "gearshape.fill", value: AppTab.settings) {
                SettingsScreen()
            }
        }
        .sheet(isPresented: $app.isAutoImportPresented) {
            AutoImportScreen()
        }
        .fullScreenCover(isPresented: Binding(get: { app.profile == nil }, set: { _ in }), onDismiss: {
            // After the cover has fully gone: presenting earlier (a fixed delay before) could be dropped,
            // and then every "Fotoğraflarımdan bul" stayed dead until the next launch.
            if app.scanAfterWelcome {
                app.scanAfterWelcome = false
                app.isAutoImportPresented = true
            }
        }) {
            WelcomeFlow()
        }
    }
}
