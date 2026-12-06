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

enum AppTab: Hashable { case today, program, progress, settings }

struct RootView: View {
    @State private var tab: AppTab = .today

    var body: some View {
        TabView(selection: $tab) {
            Tab("Aujourd'hui", systemImage: "flame.fill", value: AppTab.today) {
                TodayView(openProgram: { tab = .program })
            }
            Tab("Programme", systemImage: "chart.line.uptrend.xyaxis", value: AppTab.program) {
                ProgramScreen()
            }
            Tab("Progrès", systemImage: "chart.bar.fill", value: AppTab.progress) {
                ProgressScreen()
            }
            Tab("Réglages", systemImage: "gearshape.fill", value: AppTab.settings) {
                SettingsView()
            }
        }
        .tint(.orange)
        .environment(ProgramStore.shared)
        .environment(ReminderStore.shared)
    }
}
