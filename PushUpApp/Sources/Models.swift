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

    init(startedAt: Date, duration: TimeInterval, count: Int, source: Source) {
        id = UUID()
        self.startedAt = startedAt
        self.duration = duration
        self.count = count
        self.source = source.rawValue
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
}

/// Façon de compter pendant une séance.
enum DetectionMode: String, CaseIterable, Identifiable {
    /// iPhone posé à distance (de profil ou de face) : suivi de la tête et des épaules.
    case body
    /// iPhone posé à plat au sol sous la tête : taille du visage vue par la caméra avant.
    case floor

    var id: String { rawValue }

    var label: String {
        switch self {
        case .body: "À distance"
        case .floor: "Au sol"
        }
    }

    var hint: String {
        switch self {
        case .body: "Posez l'iPhone debout, à 1–2 m, pour qu'il voie votre tête et vos épaules."
        case .floor: "Posez l'iPhone à plat au sol, écran vers le haut, sous votre tête."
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
