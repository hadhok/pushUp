import PushUpCore
import SwiftData
import SwiftUI

/// Onglet « Profil » : objectifs, séance, et le reste rangé dans « Avancé ».
struct SettingsView: View {
    @Environment(ProgramStore.self) private var program
    @Environment(ReminderStore.self) private var reminderStore
    @Query private var sessions: [WorkoutSession]
    @AppStorage(SettingsKey.dailyGoal) private var goal = Defaults.dailyGoal
    @AppStorage(SettingsKey.voiceEnabled) private var voiceEnabled = true
    @AppStorage(SettingsKey.placement) private var placement = ""
    @AppStorage(SettingsKey.formCheck) private var formCheck = false

    private var todayTotal: Int {
        let totals = PushUpStats.dailyTotals(sessions.map(\.statEntry), calendar: .app)
        return PushUpStats.total(on: Date(), totals, calendar: .app)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Mes objectifs") {
                    Stepper(value: $goal, in: 5...500, step: 5) {
                        HStack {
                            Text("Pompes par jour")
                            Spacer()
                            Text("\(goal)")
                                .font(.headline)
                                .monospacedDigit()
                        }
                    }
                    NavigationLink {
                        ProgramView()
                    } label: {
                        SubtitledRow(title: "Programme", subtitle: programSummary)
                    }
                }

                Section("Séance") {
                    NavigationLink {
                        RemindersView()
                    } label: {
                        SubtitledRow(title: "Rappels", subtitle: reminderSummary)
                    }
                    NavigationLink {
                        SetupView()
                    } label: {
                        LabeledContent("Position de l'iPhone", value: placementSummary)
                    }
                    Toggle("Coach vocal", isOn: $voiceEnabled)
                        .tint(Color.accentOrange)
                }

                Section("Pour les curieux") {
                    NavigationLink {
                        AdvancedSettingsView()
                    } label: {
                        SubtitledRow(title: "Avancé", subtitle: "Exigence, calibrage, débogage")
                    }
                    NavigationLink {
                        DataSettingsView()
                    } label: {
                        LabeledContent("Mes données", value: "sur cet iPhone")
                    }
                }
            }
            .navigationTitle("Profil")
            .onChange(of: goal) { _, _ in ReminderScheduler.refreshAll(todayTotal: todayTotal) }
        }
    }

    private var programSummary: String {
        guard let state = program.state else { return "Aucun · en créer un" }
        if state.completed { return "Terminé · objectif \(state.goalReps) atteint" }
        return "\(state.goalReps) d'affilée · \(WeekdayFormatting.describe(state.trainingWeekdays).lowercased()) · max estimé \(state.estimatedMax)"
    }

    private var reminderSummary: String {
        let active = reminderStore.reminders.filter(\.enabled)
        if active.isEmpty { return "Aucun" }
        return active.prefix(2).map { $0.kind == .time ? "\($0.title) \($0.subtitle.lowercased())" : $0.title }.joined(separator: " · ")
            + (active.count > 2 ? " · +\(active.count - 2)" : "")
    }

    private var placementSummary: String {
        guard let p = PhonePlacement(rawValue: placement) else { return "À choisir" }
        return p == .stand && formCheck ? "Debout · bien faites" : p.label
    }
}

/// Ligne avec un titre et un sous-titre gris.
struct SubtitledRow: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(subtitle)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

/// Réglages pour les curieux : exigence du mode « bien faites », calibrage, débogage.
struct AdvancedSettingsView: View {
    @AppStorage(SettingsKey.strictness) private var strictness = Strictness.standard.rawValue
    @AppStorage(SettingsKey.showDebugTools) private var showDebugTools = false
    @AppStorage(SettingsKey.countdown) private var countdown = true
    @State private var calibrationVersion = 0

    var body: some View {
        Form {
            Section {
                Picker("Exigence", selection: $strictness) {
                    ForEach(Strictness.allCases, id: \.self) { level in
                        Text(level.label).tag(level.rawValue)
                    }
                }
            } header: {
                Text("Pompes bien faites")
            } footer: {
                Text("Quand l'option « Ne compter que les pompes bien faites » est activée : à quel point la descente, l'extension des bras et le gainage sont vérifiés.")
            }

            Section {
                LabeledContent("iPhone debout", value: calibrationText(.body))
                LabeledContent("iPhone à plat", value: calibrationText(.floor))
                Button("Réinitialiser le calibrage") {
                    CalibrationStore.reset()
                    calibrationVersion += 1
                }
            } header: {
                Text("Calibrage du comptage")
            } footer: {
                Text("L'app apprend l'amplitude de vos pompes à chaque séance et s'en sert dès la suivante. Réinitialisez si vous changez souvent la distance de l'iPhone.")
            }
            .id(calibrationVersion)

            Section {
                Toggle("Compte à rebours de 3 s", isOn: $countdown)
                    .tint(Color.accentOrange)
            } footer: {
                Text("Avant de compter : « Mettez-vous en place… 3, 2, 1 ». Les mouvements pendant l'installation ne sont pas comptés.")
            }

            Section {
                Toggle("Outils de débogage", isOn: $showDebugTools)
                    .tint(Color.accentOrange)
            } footer: {
                Text("Ajoute « Infos de débogage » au menu … pendant la séance : images par seconde, rotation, angles mesurés.")
            }

            Section {
                LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–")
            }
        }
        .navigationTitle("Avancé")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func calibrationText(_ mode: DetectionMode) -> String {
        guard let amplitude = CalibrationStore.load(mode) else { return "À apprendre" }
        return "Amplitude \(Int((amplitude * 100).rounded())) %"
    }
}

/// Données : nombre de séances, effacement, confidentialité.
struct DataSettingsView: View {
    @Environment(\.modelContext) private var context
    @Query private var sessions: [WorkoutSession]
    @State private var showDeleteConfirmation = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Séances enregistrées", value: "\(sessions.count)")
                Button("Effacer toutes les séances", role: .destructive) {
                    showDeleteConfirmation = true
                }
                .disabled(sessions.isEmpty)
            } footer: {
                Text("Vos données restent sur cet iPhone. Les images de la caméra sont analysées sur place et ne sont jamais enregistrées.")
            }
        }
        .navigationTitle("Mes données")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "Effacer les \(sessions.count) séances ?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Tout effacer", role: .destructive) {
                for session in sessions { context.delete(session) }
                try? context.save()
            }
        } message: {
            Text("Cette action est définitive.")
        }
    }
}
