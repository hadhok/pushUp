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
    var settings: Settings

    /// Réglages, en clair (lisibles aussi par la version web).
    struct Settings: Codable {
        var dailyGoal: Int?
        var countdown: Bool?
        var miniSets: Bool?
        var voiceEnabled: Bool?
        var remindersEnabled: Bool?
        var reminderMinutes: Int?
        var detectionMode: String?
        var strictness: String?
        var placement: String?
        var formCheck: Bool?
        var showDebugTools: Bool?
        var onboardingDone: Bool?
        var seenBadges: [String]?
        var programCompletions: [Double]?
        /// Amplitude apprise par mode de détection.
        var calibration: [String: Double]?
        var program: ProgramState?
        var reminders: [Reminder]?

        @MainActor
        static func current() -> Settings {
            let d = UserDefaults.standard
            var calibration: [String: Double] = [:]
            for mode in DetectionMode.allCases {
                if let v = d.object(forKey: SettingsKey.calibration(mode)) as? Double { calibration[mode.rawValue] = v }
            }
            return Settings(
                dailyGoal: d.object(forKey: SettingsKey.dailyGoal) as? Int,
                countdown: d.object(forKey: SettingsKey.countdown) as? Bool,
                miniSets: d.object(forKey: SettingsKey.miniSets) as? Bool,
                voiceEnabled: d.object(forKey: SettingsKey.voiceEnabled) as? Bool,
                remindersEnabled: d.object(forKey: SettingsKey.remindersEnabled) as? Bool,
                reminderMinutes: d.object(forKey: SettingsKey.reminderMinutes) as? Int,
                detectionMode: d.string(forKey: SettingsKey.detectionMode),
                strictness: d.string(forKey: SettingsKey.strictness),
                placement: d.string(forKey: SettingsKey.placement),
                formCheck: d.object(forKey: SettingsKey.formCheck) as? Bool,
                showDebugTools: d.object(forKey: SettingsKey.showDebugTools) as? Bool,
                onboardingDone: d.object(forKey: SettingsKey.onboardingDone) as? Bool,
                seenBadges: d.stringArray(forKey: SettingsKey.seenBadges),
                programCompletions: d.array(forKey: SettingsKey.programCompletions) as? [Double],
                calibration: calibration.isEmpty ? nil : calibration,
                program: ProgramStore.load(),
                reminders: d.data(forKey: SettingsKey.reminders).flatMap { try? JSONDecoder().decode([Reminder].self, from: $0) }
            )
        }

        @MainActor
        func apply() {
            let d = UserDefaults.standard
            func put(_ value: Any?, _ key: String) {
                if let value { d.set(value, forKey: key) } else { d.removeObject(forKey: key) }
            }
            put(dailyGoal, SettingsKey.dailyGoal)
            put(countdown, SettingsKey.countdown)
            put(miniSets, SettingsKey.miniSets)
            put(voiceEnabled, SettingsKey.voiceEnabled)
            put(remindersEnabled, SettingsKey.remindersEnabled)
            put(reminderMinutes, SettingsKey.reminderMinutes)
            put(detectionMode, SettingsKey.detectionMode)
            put(strictness, SettingsKey.strictness)
            put(placement, SettingsKey.placement)
            put(formCheck, SettingsKey.formCheck)
            put(showDebugTools, SettingsKey.showDebugTools)
            put(onboardingDone, SettingsKey.onboardingDone)
            put(seenBadges, SettingsKey.seenBadges)
            put(programCompletions, SettingsKey.programCompletions)
            for mode in DetectionMode.allCases { put(calibration?[mode.rawValue], SettingsKey.calibration(mode)) }
            put(program.flatMap { try? JSONEncoder().encode($0) }, SettingsKey.programState)
            put(reminders.flatMap { try? JSONEncoder().encode($0) }, SettingsKey.reminders)
        }
    }

    @MainActor
    static func make(sessions: [WorkoutSession]) throws -> PushUpBackup {
        PushUpBackup(
            exportedAt: Date(),
            sessions: sessions.sorted { $0.startedAt < $1.startedAt }.map(Session.init),
            settings: .current()
        )
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    static func decode(_ data: Data) throws -> PushUpBackup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let backup = try decoder.decode(PushUpBackup.self, from: data)
        guard backup.app == "PushUp" else { throw CocoaError(.fileReadCorruptFile) }
        return backup
    }

    @MainActor
    func applySettings() { settings.apply() }
}
