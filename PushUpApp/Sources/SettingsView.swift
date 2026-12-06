import PushUpCore
import SwiftData
import SwiftUI

/// Onglet « Réglages » (§4.7).
struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Query private var sessions: [WorkoutSession]
    @AppStorage(SettingsKey.dailyGoal) private var goal = Defaults.dailyGoal
    @AppStorage(SettingsKey.voiceEnabled) private var voiceEnabled = true
    @AppStorage(SettingsKey.strictness) private var strictness = Strictness.standard.rawValue
    @Environment(ReminderStore.self) private var reminderStore

    @State private var showDeleteConfirmation = false
    @State private var calibrationVersion = 0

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
                    NavigationLink {
                        RemindersView()
                    } label: {
                        LabeledContent("Rappels", value: reminderSummary)
                    }
                } footer: {
                    Text("À heure fixe certains jours, ou en arrivant dans un lieu (maison, salle de sport…).")
                }

                Section("Séance") {
                    Toggle("Annoncer le compte à voix haute", isOn: $voiceEnabled)
                }

                Section {
                    Picker("Exigence", selection: $strictness) {
                        ForEach(Strictness.allCases, id: \.self) { level in
                            Text(level.label).tag(level.rawValue)
                        }
                    }
                } header: {
                    Text("Mode Technique")
                } footer: {
                    Text("En mode Technique, seules les pompes bien faites sont comptées (descente, extension des bras, corps gainé). Placez l'iPhone de profil, à 2–3 m.")
                }

                Section {
                    LabeledContent("À distance", value: calibrationText(.body))
                    LabeledContent("Au sol", value: calibrationText(.floor))
                    Button("Réinitialiser le calibrage") {
                        CalibrationStore.reset()
                        calibrationVersion += 1
                    }
                } header: {
                    Text("Calibrage du comptage")
                } footer: {
                    Text("L'app apprend l'amplitude de vos pompes pendant chaque séance et s'en sert dès le début de la suivante. Réinitialisez si vous changez souvent la position de l'iPhone.")
                }
                .id(calibrationVersion)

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
            .onChange(of: goal) { _, _ in ReminderScheduler.refreshAll(todayTotal: todayTotal) }
        }
    }

    private func calibrationText(_ mode: DetectionMode) -> String {
        guard let amplitude = CalibrationStore.load(mode) else { return "À apprendre" }
        return "Amplitude \(Int((amplitude * 100).rounded())) %"
    }

    private var reminderSummary: String {
        let active = reminderStore.reminders.filter(\.enabled).count
        return active == 0 ? "Aucun" : "\(active) actif\(active > 1 ? "s" : "")"
    }

    private func deleteAll() {
        for session in sessions { context.delete(session) }
        try? context.save()
    }
}
