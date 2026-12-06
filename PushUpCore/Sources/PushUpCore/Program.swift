import Foundation

// Programme guidé personnalisé (§6 des specs).

/// Une série prévue.
public struct SetPlan: Sendable, Equatable, Codable {
    /// Nombre de pompes visé (minimum pour la série « max »).
    public var target: Int
    /// Dernière série : au moins `target`, puis autant que possible.
    public var isMax: Bool

    public init(target: Int, isMax: Bool) {
        self.target = target
        self.isMax = isMax
    }
}

/// Une séance prévue par le programme.
public struct PlannedSession: Sendable, Equatable {
    public var isTest: Bool
    public var level: Int
    public var day: Int
    public var sets: [SetPlan]
    public var restSeconds: Int

    /// Test : une seule série, le plus de pompes possible.
    public static func test(level: Int) -> PlannedSession {
        PlannedSession(isTest: true, level: level, day: 0, sets: [SetPlan(target: 0, isMax: true)], restSeconds: 0)
    }

    public var totalTarget: Int { sets.map(\.target).reduce(0, +) }
}

public enum Effort: String, Sendable, Codable, CaseIterable {
    case easy, ok, hard

    public var label: String {
        switch self {
        case .easy: "Facile"
        case .ok: "Correct"
        case .hard: "Difficile"
        }
    }
}

/// État du programme de l'utilisateur (un seul programme actif).
public struct ProgramState: Sendable, Equatable, Codable {
    /// Objectif : nombre de pompes d'affilée.
    public var goalReps: Int
    /// Jours d'entraînement (Calendar.weekday : 1 = dimanche … 7 = samedi).
    public var trainingWeekdays: [Int]
    public var level: Int
    public var day: Int
    public var consecutiveFailures: Int
    public var sessionsSinceTest: Int
    public var nextIsTest: Bool
    public var completed: Bool
    public var startedAt: Date
    public var lastSessionAt: Date?
    public var lastTestMax: Int?
    /// Meilleure série réalisée dans le programme.
    public var bestSet: Int

    public init(goalReps: Int, trainingWeekdays: [Int], level: Int, startedAt: Date, lastTestMax: Int?) {
        self.goalReps = goalReps
        self.trainingWeekdays = trainingWeekdays
        self.level = level
        self.day = 1
        self.consecutiveFailures = 0
        self.sessionsSinceTest = 0
        self.nextIsTest = false
        self.completed = false
        self.startedAt = startedAt
        self.lastSessionAt = nil
        self.lastTestMax = lastTestMax
        self.bestSet = lastTestMax ?? 0
    }
}

public enum ProgramOutcome: Sendable, Equatable {
    /// Séance réussie ; `skippedDay` si un jour a été sauté (séance facile et largement réussie).
    case advanced(skippedDay: Bool)
    /// Séance à refaire.
    case repeatSession
    /// Deux échecs de suite : retour à la séance précédente.
    case steppedBack
    /// Test terminé : nouveau niveau.
    case tested(max: Int, level: Int)
    /// Objectif atteint.
    case completed(max: Int)

    public var message: String {
        switch self {
        case .advanced(true): "Séance réussie haut la main : vous sautez une étape !"
        case .advanced(false): "Séance réussie : on passe à la suite."
        case .repeatSession: "Séance presque réussie : on la refait la prochaine fois."
        case .steppedBack: "Deux séances difficiles : on revient une étape en arrière pour mieux repartir."
        case .tested(let max, let level): "Test : \(max) pompes d'affilée. Programme réglé au niveau \(level)."
        case .completed(let max): "Objectif atteint : \(max) pompes d'affilée ! 🎉"
        }
    }
}

public enum ProgramEngine {
    public static let levelCount = 10
    /// Test de contrôle toutes les N séances (≈ 2 semaines à 3 séances par semaine).
    public static let sessionsBetweenTests = 6
    /// Sans séance depuis plus longtemps, un test est proposé à la reprise.
    public static let retestAfterDays = 14

    /// Séances par niveau : 3 jours de 5 séries (la dernière est la série « max », valeur = minimum).
    static let levels: [(days: [[Int]], rest: Int)] = [
        ([[2, 3, 2, 2, 3], [3, 4, 2, 3, 4], [4, 5, 4, 4, 5]], 60),
        ([[5, 6, 4, 4, 6], [6, 7, 6, 6, 7], [7, 8, 7, 7, 8]], 60),
        ([[9, 11, 8, 8, 10], [10, 12, 9, 9, 12], [12, 13, 10, 10, 14]], 60),
        ([[14, 16, 12, 12, 16], [16, 18, 14, 14, 18], [18, 20, 16, 16, 20]], 75),
        ([[20, 22, 18, 18, 22], [22, 25, 20, 20, 25], [25, 28, 22, 22, 28]], 75),
        ([[28, 30, 25, 25, 30], [30, 34, 28, 28, 34], [34, 38, 30, 30, 38]], 90),
        ([[36, 40, 34, 34, 40], [40, 45, 36, 36, 45], [45, 50, 40, 40, 50]], 90),
        ([[48, 52, 44, 44, 55], [52, 58, 48, 48, 60], [56, 62, 52, 52, 65]], 105),
        ([[60, 66, 55, 55, 70], [65, 72, 60, 60, 78], [70, 78, 65, 65, 85]], 120),
        ([[75, 80, 70, 70, 90], [80, 85, 75, 75, 95], [85, 90, 80, 80, 100]], 120),
    ]

    /// Niveau de départ selon le résultat du test (§6.2).
    public static func startingLevel(forMax max: Int) -> Int {
        let thresholds = [5, 10, 20, 25, 30, 40, 50, 60, 75]
        return 1 + thresholds.filter { max > $0 }.count
    }

    public static func session(level: Int, day: Int) -> PlannedSession {
        let l = min(max(level, 1), levelCount)
        let d = min(max(day, 1), 3)
        let entry = levels[l - 1]
        let reps = entry.days[d - 1]
        let sets = reps.enumerated().map { SetPlan(target: $0.element, isMax: $0.offset == reps.count - 1) }
        return PlannedSession(isTest: false, level: l, day: d, sets: sets, restSeconds: entry.rest)
    }

    /// Prochaine séance du programme.
    public static func plannedSession(_ state: ProgramState) -> PlannedSession {
        state.nextIsTest ? .test(level: state.level) : session(level: state.level, day: state.day)
    }

    /// Démarre un programme. Renvoie un programme déjà terminé si le test atteint l'objectif.
    public static func start(goalReps: Int, trainingWeekdays: [Int], testMax: Int, at date: Date) -> ProgramState {
        var s = ProgramState(
            goalReps: goalReps, trainingWeekdays: trainingWeekdays,
            level: startingLevel(forMax: testMax), startedAt: date, lastTestMax: testMax
        )
        s.completed = testMax >= goalReps
        return s
    }

    /// À la reprise après une longue pause, la prochaine séance devient un test.
    public static func checkInactivity(_ state: ProgramState, now: Date) -> ProgramState {
        guard let last = state.lastSessionAt, !state.completed else { return state }
        var s = state
        if now.timeIntervalSince(last) > Double(retestAfterDays) * 86_400 { s.nextIsTest = true }
        return s
    }

    /// Applique le résultat d'une séance (§6.4) : progression, répétition, retour en arrière, test.
    public static func apply(setReps: [Int], effort: Effort?, to state: ProgramState, at date: Date) -> (ProgramState, ProgramOutcome) {
        var s = state
        let plan = plannedSession(state)
        s.lastSessionAt = date
        s.bestSet = max(s.bestSet, setReps.max() ?? 0)

        if plan.isTest {
            let best = setReps.max() ?? 0
            s.lastTestMax = best
            s.nextIsTest = false
            s.sessionsSinceTest = 0
            s.consecutiveFailures = 0
            if best >= s.goalReps {
                s.completed = true
                return (s, .completed(max: best))
            }
            s.level = startingLevel(forMax: best)
            s.day = 1
            return (s, .tested(max: best, level: s.level))
        }

        // Objectif atteint pendant une série « max » d'une séance normale.
        if let best = setReps.max(), best >= s.goalReps {
            s.completed = true
            return (s, .completed(max: best))
        }

        let reps = plan.sets.indices.map { $0 < setReps.count ? setReps[$0] : 0 }
        let allMet = zip(reps, plan.sets).allSatisfy { $0 >= $1.target }
        let bigMiss = zip(reps, plan.sets).contains { Double($0) < 0.8 * Double($1.target) }
        s.sessionsSinceTest += 1

        let outcome: ProgramOutcome
        if allMet {
            s.consecutiveFailures = 0
            let maxTarget = plan.sets.last?.target ?? 0
            let skip = effort == .easy && Double(reps.last ?? 0) >= 1.2 * Double(maxTarget)
            advance(&s, by: skip ? 2 : 1)
            outcome = .advanced(skippedDay: skip)
        } else if bigMiss {
            s.consecutiveFailures += 1
            if s.consecutiveFailures >= 2 {
                stepBack(&s)
                s.consecutiveFailures = 0
                outcome = .steppedBack
            } else {
                outcome = .repeatSession
            }
        } else {
            outcome = .repeatSession
        }

        if s.sessionsSinceTest >= sessionsBetweenTests { s.nextIsTest = true }
        // Prêt pour le test final : la prochaine série « max » viserait déjà l'objectif.
        if !s.nextIsTest, (session(level: s.level, day: s.day).sets.last?.target ?? 0) >= s.goalReps {
            s.nextIsTest = true
        }
        return (s, outcome)
    }

    private static func advance(_ s: inout ProgramState, by steps: Int) {
        for _ in 0..<steps {
            if s.day < 3 {
                s.day += 1
            } else if s.level < levelCount {
                s.level += 1
                s.day = 1
            } else {
                s.nextIsTest = true // fin du dernier niveau : test final
            }
        }
    }

    private static func stepBack(_ s: inout ProgramState) {
        if s.day > 1 {
            s.day -= 1
        } else if s.level > 1 {
            s.level -= 1
            s.day = 3
        }
    }

    // MARK: - Calendrier

    public static func isTrainingDay(_ date: Date, weekdays: [Int], calendar: Calendar) -> Bool {
        weekdays.isEmpty || weekdays.contains(calendar.component(.weekday, from: date))
    }

    /// Prochain jour d'entraînement à partir d'aujourd'hui (inclus).
    public static func nextTrainingDay(from date: Date, weekdays: [Int], calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: date)
        for offset in 0..<7 {
            if let d = calendar.date(byAdding: .day, value: offset, to: start), isTrainingDay(d, weekdays: weekdays, calendar: calendar) {
                return d
            }
        }
        return start
    }

    /// Une séance du programme est-elle à faire aujourd'hui ?
    public static func isSessionDue(_ state: ProgramState, now: Date, calendar: Calendar) -> Bool {
        guard !state.completed, isTrainingDay(now, weekdays: state.trainingWeekdays, calendar: calendar) else { return false }
        if let last = state.lastSessionAt, calendar.isDate(last, inSameDayAs: now) { return false }
        return true
    }
}
