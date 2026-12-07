import Foundation
import PushUpCore
import SwiftData

/// Une séance enregistrée (comptée par la caméra ou saisie à la main).
@Model
final class WorkoutSession {
    var id: UUID
    var startedAt: Date
    var duration: TimeInterval
    var count: Int
    /// "camera" ou "manual".
    var source: String
    /// Séance du programme : test, niveau, jour, pompes par série.
    var isTest: Bool = false
    var programLevel: Int? = nil
    var programDay: Int? = nil
    /// Mini-série d'un jour de repos.
    var isMiniSet: Bool = false
    var setReps: [Int] = []
    /// Détail de chaque pompe, pour l'analyse (tableaux parallèles, un élément par pompe).
    var repTimes: [Double] = []
    var repDurations: [Double] = []
    /// Amplitude (fraction de l'image), −1 si non mesurée.
    var repAmplitudes: [Double] = []
    /// Score de forme, −1 si non mesuré.
    var repScores: [Int] = []
    var repSets: [Int] = []
    /// Mode de détection utilisé (DetectionMode.rawValue), vide pour une saisie manuelle.
    var mode: String = ""

    init(
        startedAt: Date, duration: TimeInterval, count: Int, source: Source,
        isTest: Bool = false, programLevel: Int? = nil, programDay: Int? = nil, setReps: [Int] = [],
        reps: [RepSample] = [], mode: DetectionMode? = nil, isMiniSet: Bool = false
    ) {
        id = UUID()
        self.startedAt = startedAt
        self.duration = duration
        self.count = count
        self.source = source.rawValue
        self.isTest = isTest
        self.programLevel = programLevel
        self.programDay = programDay
        self.isMiniSet = isMiniSet
        self.setReps = setReps
        repTimes = reps.map(\.time)
        repDurations = reps.map(\.duration)
        repAmplitudes = reps.map { $0.amplitude ?? -1 }
        repScores = reps.map { $0.score ?? -1 }
        repSets = reps.map(\.set)
        self.mode = mode?.rawValue ?? ""
    }

    var reps: [RepSample] {
        let n = [repTimes.count, repDurations.count, repAmplitudes.count, repScores.count, repSets.count].min() ?? 0
        return (0..<n).map { i in
            RepSample(
                time: repTimes[i], duration: repDurations[i],
                amplitude: repAmplitudes[i] >= 0 ? repAmplitudes[i] : nil,
                score: repScores[i] >= 0 ? repScores[i] : nil,
                set: repSets[i]
            )
        }
    }

    var detectionMode: DetectionMode? { DetectionMode(rawValue: mode) }

    /// Plus grande série de la séance (0 pour une saisie manuelle).
    var bestSet: Int {
        if isManual { return 0 }
        return setReps.max() ?? count
    }

    var badgeRecord: BadgeRecord {
        BadgeRecord(date: startedAt, count: count, bestSet: bestSet, programLevel: programLevel)
    }

    var programLabel: String? {
        if isTest { return "Test" }
        guard let level = programLevel, let day = programDay else { return nil }
        return day == 0 ? "Séance légère" : "Niveau \(level) · J\(day)"
    }

    enum Source: String {
        case camera, manual
    }

    var isManual: Bool { source == Source.manual.rawValue }
    var statEntry: StatEntry { StatEntry(date: startedAt, count: count) }
}

/// Clés des réglages (UserDefaults / @AppStorage).
enum SettingsKey {
    static let dailyGoal = "dailyGoal"
    /// Compte à rebours de 3 s avant de compter.
    static let countdown = "countdown"
    /// Mini-séries les jours de repos du programme.
    static let miniSets = "miniSets"
    static let voiceEnabled = "voiceEnabled"
    static let remindersEnabled = "remindersEnabled"
    /// Minutes depuis minuit.
    static let reminderMinutes = "reminderMinutes"
    static let detectionMode = "detectionMode"
    static let programState = "programState"
    static let reminders = "reminders"
    static let strictness = "strictness"
    /// Amplitude apprise par mode (fraction de l'image), pour le calibrage automatique.
    static func calibration(_ mode: DetectionMode) -> String { "calibration.\(mode.rawValue)" }
    static let seenBadges = "badges.seen"
    /// Position de l'iPhone choisie avant la première séance (PhonePlacement), vide tant qu'elle n'est pas choisie.
    static let placement = "placement"
    /// « Ne compter que les pompes bien faites » (mode Technique).
    static let formCheck = "formCheck"
    static let showDebugTools = "showDebugTools"
    static let onboardingDone = "onboardingDone"
    static let programCompletions = "program.completions"
}

/// Résultat d'une séance de comptage.
struct WorkoutResult {
    var count: Int
    var startedAt: Date
    var duration: TimeInterval
    /// Pompes par série (séance guidée), sinon vide.
    var setReps: [Int]
    /// Détail de chaque pompe (temps depuis le début de la séance).
    var reps: [RepSample] = []
    var mode: DetectionMode = .body
}

/// Façon de compter pendant une séance.
enum DetectionMode: String, CaseIterable, Identifiable {
    /// iPhone posé à distance (de profil ou de face) : suivi de la tête et des épaules.
    case body
    /// iPhone posé à plat au sol sous la tête : taille du visage vue par la caméra avant.
    case floor
    /// iPhone posé à distance, de profil : contrôle de la qualité de chaque pompe.
    case form

    var id: String { rawValue }

    var label: String {
        switch self {
        case .body: "À distance"
        case .floor: "Au sol"
        case .form: "Technique"
        }
    }

    var hint: String {
        switch self {
        case .body: "Posez l'iPhone debout, à 1–2 m, pour qu'il voie votre tête et vos épaules."
        case .floor: "Posez l'iPhone à plat au sol, écran vers le haut, sous votre tête."
        case .form: "Posez l'iPhone debout, de profil, à 1,5–2,5 m : tout le corps doit être visible. Les pompes incomplètes ne comptent pas."
        }
    }
}

/// Où l'iPhone est posé pendant la séance.
enum PhonePlacement: String, CaseIterable {
    /// Debout, à 1–2 m.
    case stand
    /// À plat au sol, sous la tête.
    case floor

    var label: String {
        switch self {
        case .stand: "Debout"
        case .floor: "À plat"
        }
    }
}

/// Mode de détection déduit de la position de l'iPhone et de l'option « pompes bien faites ».
enum WorkoutPreferences {
    static var placement: PhonePlacement? {
        PhonePlacement(rawValue: UserDefaults.standard.string(forKey: SettingsKey.placement) ?? "")
    }

    static var mode: DetectionMode {
        mode(placement: placement ?? .stand, formCheck: UserDefaults.standard.bool(forKey: SettingsKey.formCheck))
    }

    static func mode(placement: PhonePlacement, formCheck: Bool) -> DetectionMode {
        switch placement {
        case .floor: .floor
        case .stand: formCheck ? .form : .body
        }
    }

    /// Reprend le mode choisi avec l'ancienne interface, pour ne pas reposer la question.
    static func migrateLegacyMode() {
        let defaults = UserDefaults.standard
        guard placement == nil, let raw = defaults.string(forKey: SettingsKey.detectionMode),
              let legacy = DetectionMode(rawValue: raw) else { return }
        defaults.set(legacy == .floor ? PhonePlacement.floor.rawValue : PhonePlacement.stand.rawValue, forKey: SettingsKey.placement)
        defaults.set(legacy == .form, forKey: SettingsKey.formCheck)
    }
}

enum Defaults {
    static let dailyGoal = 50
    static let reminderMinutes = 18 * 60
}

extension Calendar {
    /// Calendrier de l'utilisateur, semaine commençant selon ses réglages régionaux.
    static var app: Calendar { Calendar.autoupdatingCurrent }
}
