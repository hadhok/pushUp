import SwiftData
import SwiftUI

@main
struct PushUpApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(for: WorkoutSession.self)
    }
}

struct RootView: View {
    var body: some View {
        TabView {
            Tab("Aujourd'hui", systemImage: "flame.fill") {
                TodayView()
            }
            Tab("Progrès", systemImage: "chart.bar.fill") {
                ProgressScreen()
            }
            Tab("Réglages", systemImage: "gearshape.fill") {
                SettingsView()
            }
        }
        .tint(.orange)
    }
}
