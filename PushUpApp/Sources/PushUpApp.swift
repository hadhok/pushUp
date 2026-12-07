import SwiftData
import SwiftUI

@main
struct PushUpApp: App {
    init() {
        WorkoutPreferences.migrateLegacyMode()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(for: WorkoutSession.self)
    }
}

enum AppTab: Hashable { case today, progress, profile }

/// 3 onglets : Aujourd'hui, Progrès, Profil. Premier lancement en plein écran.
struct RootView: View {
    @Query private var sessions: [WorkoutSession]
    @AppStorage(SettingsKey.onboardingDone) private var onboardingDone = false
    @State private var tab: AppTab = .today
    @State private var showOnboarding = false

    var body: some View {
        TabView(selection: $tab) {
            Tab("Aujourd'hui", systemImage: "house.fill", value: AppTab.today) {
                TodayView()
            }
            Tab("Progrès", systemImage: "chart.bar.fill", value: AppTab.progress) {
                ProgressScreen()
            }
            Tab("Profil", systemImage: "person.crop.circle", value: AppTab.profile) {
                SettingsView()
            }
        }
        .tint(Color.accentOrange)
        .environment(ProgramStore.shared)
        .environment(ReminderStore.shared)
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView {
                onboardingDone = true
                showOnboarding = false
            }
            .environment(ProgramStore.shared)
            .environment(ReminderStore.shared)
        }
        .onAppear {
            guard !onboardingDone else { return }
            // Déjà utilisée avec l'ancienne interface : pas de premier lancement.
            if !sessions.isEmpty || ProgramStore.shared.state != nil {
                onboardingDone = true
            } else {
                showOnboarding = true
            }
        }
    }
}
