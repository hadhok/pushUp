import Foundation
import PushUpCore

/// Amplitude des pompes mémorisée par mode, pour démarrer chaque séance déjà calibrée.
enum CalibrationStore {
    static func load(_ mode: DetectionMode) -> Double? {
        let value = UserDefaults.standard.double(forKey: SettingsKey.calibration(mode))
        return value > 0 ? value : nil
    }

    /// Mémorise l'amplitude apprise (moyenne avec la précédente, pour lisser d'une séance à l'autre).
    static func save(_ learned: Double, for mode: DetectionMode) {
        guard learned > 0 else { return }
        let value = load(mode).map { 0.5 * $0 + 0.5 * learned } ?? learned
        UserDefaults.standard.set(value, forKey: SettingsKey.calibration(mode))
    }

    static func reset() {
        for mode in DetectionMode.allCases { UserDefaults.standard.removeObject(forKey: SettingsKey.calibration(mode)) }
    }
}

/// Badges : calcul à partir de l'historique, et suivi de ceux déjà montrés à l'utilisateur.
enum BadgeCenter {
    static var programCompletions: [Date] {
        (UserDefaults.standard.array(forKey: SettingsKey.programCompletions) as? [Double] ?? []).map(Date.init(timeIntervalSince1970:))
    }

    static func recordProgramCompletion(at date: Date = Date()) {
        let list = (UserDefaults.standard.array(forKey: SettingsKey.programCompletions) as? [Double] ?? []) + [date.timeIntervalSince1970]
        UserDefaults.standard.set(list, forKey: SettingsKey.programCompletions)
    }

    static func evaluate(_ sessions: [WorkoutSession]) -> [BadgeStatus] {
        let goal = UserDefaults.standard.object(forKey: SettingsKey.dailyGoal) as? Int ?? Defaults.dailyGoal
        return BadgeEngine.evaluate(sessions.map(\.badgeRecord), goal: goal, programCompletions: programCompletions, calendar: .app)
    }

    /// Badges débloqués pas encore montrés ; ils sont marqués comme vus.
    /// Au tout premier appel, l'historique existant est marqué comme vu sans rien annoncer.
    static func consumeNew(_ statuses: [BadgeStatus]) -> [Badge] {
        let defaults = UserDefaults.standard
        let unlocked = statuses.filter(\.isUnlocked).map(\.badge)
        guard let seen = defaults.stringArray(forKey: SettingsKey.seenBadges) else {
            defaults.set(unlocked.map(\.id), forKey: SettingsKey.seenBadges)
            return []
        }
        let seenSet = Set(seen)
        let fresh = unlocked.filter { !seenSet.contains($0.id) }
        if !fresh.isEmpty { defaults.set(seen + fresh.map(\.id), forKey: SettingsKey.seenBadges) }
        return fresh
    }

    /// À appeler au lancement : initialise la liste des badges vus avec l'historique existant.
    static func markExistingAsSeen(_ sessions: [WorkoutSession]) {
        if UserDefaults.standard.stringArray(forKey: SettingsKey.seenBadges) == nil {
            _ = consumeNew(evaluate(sessions))
        }
    }
}
