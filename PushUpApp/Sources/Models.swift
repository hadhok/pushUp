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
    var setReps: [Int] = []

    init(
        startedAt: Date, duration: TimeInterval, count: Int, source: Source,
        isTest: Bool = false, programLevel: Int? = nil, programDay: Int? = nil, setReps: [Int] = []
    ) {
        id = UUID()
        self.startedAt = startedAt
        self.duration = duration
        self.count = count
        self.source = source.rawValue
        self.isTest = isTest
        self.programLevel = programLevel
        self.programDay = programDay
        self.setReps = setReps
    }

    var programLabel: String? {
        if isTest { return "Test" }
        guard let level = programLevel, let day = programDay else { return nil }
        return "Niveau \(level) · J\(day)"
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
    static let voiceEnabled = "voiceEnabled"
    static let remindersEnabled = "remindersEnabled"
    /// Minutes depuis minuit.
    static let reminderMinutes = "reminderMinutes"
    static let detectionMode = "detectionMode"
    static let programState = "programState"
    static let reminders = "reminders"
    static let strictness = "strictness"
}

/// Résultat d'une séance de comptage.
struct WorkoutResult {
    var count: Int
    var startedAt: Date
    var duration: TimeInterval
    /// Pompes par série (séance guidée), sinon vide.
    var setReps: [Int]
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

enum Defaults {
    static let dailyGoal = 50
    static let reminderMinutes = 18 * 60
}

extension Calendar {
    /// Calendrier de l'utilisateur, semaine commençant selon ses réglages régionaux.
    static var app: Calendar { Calendar.autoupdatingCurrent }
}
