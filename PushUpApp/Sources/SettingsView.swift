import PushUpCore
import SwiftData
import SwiftUI

/// Onglet « Réglages » (§4.7).
struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Query private var sessions: [WorkoutSession]
    @AppStorage(SettingsKey.dailyGoal) private var goal = Defaults.dailyGoal
    @AppStorage(SettingsKey.voiceEnabled) private var voiceEnabled = true
    @AppStorage(SettingsKey.remindersEnabled) private var remindersEnabled = false
    @AppStorage(SettingsKey.reminderMinutes) private var reminderMinutes = Defaults.reminderMinutes

    @State private var showDeleteConfirmation = false
    @State private var notificationsDenied = false

    private var reminderTime: Binding<Date> {
        Binding {
            Calendar.app.date(bySettingHour: reminderMinutes / 60, minute: reminderMinutes % 60, second: 0, of: Date()) ?? Date()
        } set: { date in
            let c = Calendar.app.dateComponents([.hour, .minute], from: date)
            reminderMinutes = (c.hour ?? 18) * 60 + (c.minute ?? 0)
        }
    }

    private var todayTotal: Int {
        let totals = PushUpStats.dailyTotals(sessions.map(\.statEntry), calendar: .app)
        return PushUpStats.total(on: Date(), totals, calendar: .app)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $goal, in: 5...500, step: 5) {
                        HStack {
                            Text("Objectif quotidien")
                            Spacer()
                            Text("\(goal) pompes")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                } footer: {
                    Text("Total de pompes à faire chaque jour, toutes séances confondues. Il sert aussi à calculer votre série de jours.")
                }

                Section {
                    Toggle("Rappel quotidien", isOn: $remindersEnabled)
                    if remindersEnabled {
                        DatePicker("Heure", selection: reminderTime, displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    if notificationsDenied {
                        Text("Les notifications sont désactivées pour PushUp dans les Réglages de l'iPhone.")
                            .foregroundStyle(.red)
                    } else {
                        Text("Pas de rappel les jours où l'objectif est déjà atteint.")
                    }
                }

                Section("Séance") {
                    Toggle("Annoncer le compte à voix haute", isOn: $voiceEnabled)
                }

                Section {
                    LabeledContent("Séances enregistrées", value: "\(sessions.count)")
                    Button("Effacer toutes les séances", role: .destructive) {
                        showDeleteConfirmation = true
                    }
                    .disabled(sessions.isEmpty)
                } header: {
                    Text("Données")
                } footer: {
                    Text("Vos données restent sur cet iPhone. Les images de la caméra ne sont jamais enregistrées.")
                }

                Section {
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–")
                }
            }
            .navigationTitle("Réglages")
            .confirmationDialog(
                "Effacer les \(sessions.count) séances ?",
                isPresented: $showDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Tout effacer", role: .destructive, action: deleteAll)
            } message: {
                Text("Cette action est définitive.")
            }
            .onChange(of: remindersEnabled) { _, enabled in
                if enabled {
                    Task {
                        let granted = await ReminderScheduler.requestAuthorization()
                        notificationsDenied = !granted
                        if !granted { remindersEnabled = false }
                        refreshReminders()
                    }
                } else {
                    refreshReminders()
                }
            }
            .onChange(of: reminderMinutes) { _, _ in refreshReminders() }
            .onChange(of: goal) { _, _ in refreshReminders() }
        }
    }

    private func refreshReminders() {
        ReminderScheduler.refresh(enabled: remindersEnabled, minutes: reminderMinutes, goal: goal, todayTotal: todayTotal)
    }

    private func deleteAll() {
        for session in sessions { context.delete(session) }
        try? context.save()
    }
}
