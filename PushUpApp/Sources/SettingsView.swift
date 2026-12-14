import PushUpCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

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
                        SubtitledRow(title: "Mes données", subtitle: "Sauvegarde, restauration, effacement")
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
    @State private var backupURL: URL?
    @State private var showImporter = false
    @State private var pendingRestore: PushUpBackup?
    @State private var backupMessage: String?

    var body: some View {
        Form {
            Section {
                Button("Créer une sauvegarde", systemImage: "square.and.arrow.down") { makeBackup() }
                if let backupURL {
                    ShareLink(item: backupURL) {
                        Label("Enregistrer ou envoyer le fichier", systemImage: "square.and.arrow.up")
                    }
                }
                Button("Restaurer une sauvegarde", systemImage: "arrow.counterclockwise") { showImporter = true }
            } header: {
                Text("Sauvegarde")
            } footer: {
                Text("Le fichier contient vos séances, votre programme, vos rappels et vos réglages. Enregistrez-le dans Fichiers, puis restaurez-le dans une autre installation de PushUp (SideStore, nouvel iPhone…).")
            }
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
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            readBackup(result)
        }
        .confirmationDialog(
            "Remplacer vos données ?",
            isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
            titleVisibility: .visible,
            presenting: pendingRestore
        ) { backup in
            Button("Remplacer par la sauvegarde", role: .destructive) { restore(backup) }
        } message: { backup in
            Text("Sauvegarde du \(backup.exportedAt.formatted(date: .long, time: .shortened)) : \(backup.sessions.count) séances. Les \(sessions.count) séances actuelles et vos réglages seront remplacés.")
        }
        .alert(backupMessage ?? "", isPresented: Binding(get: { backupMessage != nil }, set: { if !$0 { backupMessage = nil } })) {
            Button("OK") {}
        }
    }

    private func makeBackup() {
        do {
            let data = try PushUpBackup.make(sessions: sessions).encoded()
            let day = Date().formatted(.iso8601.year().month().day())
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("PushUp-sauvegarde-\(day).json")
            try data.write(to: url, options: .atomic)
            backupURL = url
        } catch {
            backupMessage = "Impossible de créer la sauvegarde."
        }
    }

    private func readBackup(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), let backup = try? PushUpBackup.decode(data) else {
            backupMessage = "Ce fichier n'est pas une sauvegarde PushUp."
            return
        }
        pendingRestore = backup
    }

    private func restore(_ backup: PushUpBackup) {
        for session in sessions { context.delete(session) }
        for session in backup.sessions { context.insert(session.model) }
        try? context.save()
        backup.applySettings()
        ProgramStore.shared.reload()
        ReminderStore.shared.reload()
        let today = Calendar.current.startOfDay(for: Date())
        ReminderScheduler.refreshAll(todayTotal: backup.sessions.filter { $0.startedAt >= today }.reduce(0) { $0 + $1.count })
        backupMessage = "\(backup.sessions.count) séances restaurées."
    }
}

/// Sauvegarde complète (séances + réglages), pour passer d'une installation de PushUp à une autre.
struct PushUpBackup: Codable {
    struct Session: Codable {
        var id: UUID
        var startedAt: Date
        var duration: TimeInterval
        var count: Int
        var source: String
        var isTest: Bool
        var programLevel: Int?
        var programDay: Int?
        var isMiniSet: Bool
        var setReps: [Int]
        var repTimes: [Double]
        var repDurations: [Double]
        var repAmplitudes: [Double]
        var repScores: [Int]
        var repSets: [Int]
        var mode: String

        init(_ s: WorkoutSession) {
            id = s.id; startedAt = s.startedAt; duration = s.duration; count = s.count; source = s.source
            isTest = s.isTest; programLevel = s.programLevel; programDay = s.programDay; isMiniSet = s.isMiniSet
            setReps = s.setReps; repTimes = s.repTimes; repDurations = s.repDurations
            repAmplitudes = s.repAmplitudes; repScores = s.repScores; repSets = s.repSets; mode = s.mode
        }

        var model: WorkoutSession {
            let s = WorkoutSession(
                startedAt: startedAt, duration: duration, count: count,
                source: WorkoutSession.Source(rawValue: source) ?? .manual
            )
            s.id = id; s.source = source; s.isTest = isTest; s.programLevel = programLevel; s.programDay = programDay
            s.isMiniSet = isMiniSet; s.setReps = setReps; s.repTimes = repTimes; s.repDurations = repDurations
            s.repAmplitudes = repAmplitudes; s.repScores = repScores; s.repSets = repSets; s.mode = mode
            return s
        }
    }

    var app = "PushUp"
    var version = 1
    var exportedAt: Date
    var sessions: [Session]
    /// Réglages (UserDefaults), en property list binaire.
    var settings: Data

    static var settingsKeys: [String] {
        [
            SettingsKey.dailyGoal, SettingsKey.countdown, SettingsKey.miniSets, SettingsKey.voiceEnabled,
            SettingsKey.remindersEnabled, SettingsKey.reminderMinutes, SettingsKey.detectionMode,
            SettingsKey.programState, SettingsKey.reminders, SettingsKey.strictness, SettingsKey.seenBadges,
            SettingsKey.placement, SettingsKey.formCheck, SettingsKey.showDebugTools, SettingsKey.onboardingDone,
            SettingsKey.programCompletions,
        ] + DetectionMode.allCases.map(SettingsKey.calibration)
    }

    static func make(sessions: [WorkoutSession]) throws -> PushUpBackup {
        var values: [String: Any] = [:]
        for key in settingsKeys {
            if let value = UserDefaults.standard.object(forKey: key) { values[key] = value }
        }
        let settings = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
        return PushUpBackup(
            exportedAt: Date(),
            sessions: sessions.sorted { $0.startedAt < $1.startedAt }.map(Session.init),
            settings: settings
        )
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    static func decode(_ data: Data) throws -> PushUpBackup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let backup = try decoder.decode(PushUpBackup.self, from: data)
        guard backup.app == "PushUp" else { throw CocoaError(.fileReadCorruptFile) }
        return backup
    }

    func applySettings() {
        let values = (try? PropertyListSerialization.propertyList(from: settings, format: nil)) as? [String: Any] ?? [:]
        let defaults = UserDefaults.standard
        for key in Self.settingsKeys {
            if let value = values[key] { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
    }
}
