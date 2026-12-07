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
    /// Mini-série d'un jour de repos : une série facile, hors programme.
    public var isMini: Bool = false
    /// Séance légère d'affûtage avant le test final : volume réduit, sans série jusqu'à l'échec.
    public var isTaper: Bool = false

    /// Mini-série facile d'un jour de repos (« grease the groove ») : s'arrête à l'objectif.
    public static func mini(target: Int) -> PlannedSession {
        PlannedSession(isTest: false, level: 0, day: 0, sets: [SetPlan(target: max(1, target), isMax: false)], restSeconds: 0, isMini: true)
    }

    /// Affûtage : 3 séries faciles (≈ moitié du volume d'une séance), aucune jusqu'à l'échec.
    public static func taper(max m: Int, restSeconds: Int) -> PlannedSession {
        let target = max(1, Int((Double(max(m, 1)) * ProgramEngine.taperRatio).rounded()))
        return PlannedSession(isTest: false, level: ProgramEngine.startingLevel(forMax: m), day: 0,
                              sets: Array(repeating: SetPlan(target: target, isMax: false), count: ProgramEngine.taperSets),
                              restSeconds: restSeconds, isTaper: true)
    }

    /// Test : une seule série, le plus de pompes possible.
    public static func test(level: Int) -> PlannedSession {
        PlannedSession(isTest: true, level: level, day: 0, sets: [SetPlan(target: 0, isMax: true)], restSeconds: 0)
    }

    public var totalTarget: Int { sets.map(\.target).reduce(0, +) }
}

/// Une séance prévue dans la projection du programme.
public struct ProjectedSession: Sendable, Equatable {
    public var date: Date
    public var plan: PlannedSession
    /// Maximum estimé au moment de cette séance.
    public var estimatedMax: Int
    /// Test final : l'objectif est atteint si le test passe.
    public var isFinalTest: Bool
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
///
/// Les séances sont calculées à partir du **maximum estimé** (pompes d'affilée), mis à jour
/// après chaque séance grâce à la dernière série, faite jusqu'à l'échec.
public struct ProgramState: Sendable, Equatable, Codable {
    /// Objectif : nombre de pompes d'affilée.
    public var goalReps: Int
    /// Jours d'entraînement (Calendar.weekday : 1 = dimanche … 7 = samedi).
    public var trainingWeekdays: [Int]
    /// Palier 1…10 déduit du maximum estimé (affichage, badges).
    public var level: Int
    /// Jour du cycle de 3 séances (intensité croissante).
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
    /// Maximum d'affilée estimé : base de calcul de toutes les séries.
    public var estimatedMax: Int
    /// Séances « Difficile » d'affilée.
    public var consecutiveHard: Int
    /// Repos ajouté après plusieurs séances difficiles (secondes).
    public var restBonus: Int
    /// Objectif à portée : la prochaine séance est la séance légère d'affûtage.
    public var taperDue: Bool
    /// Affûtage fait : repos complet, puis test final.
    public var afterTaper: Bool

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
        self.estimatedMax = max(1, lastTestMax ?? ProgramEngine.typicalMax(level: level))
        self.consecutiveHard = 0
        self.restBonus = 0
        self.taperDue = false
        self.afterTaper = false
    }

    private enum CodingKeys: String, CodingKey {
        case goalReps, trainingWeekdays, level, day, consecutiveFailures, sessionsSinceTest, nextIsTest, completed
        case startedAt, lastSessionAt, lastTestMax, bestSet, estimatedMax, consecutiveHard, restBonus
        case taperDue, afterTaper
    }

    /// Lit aussi les programmes enregistrés avant le calcul par maximum estimé.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        goalReps = try c.decode(Int.self, forKey: .goalReps)
        trainingWeekdays = try c.decode([Int].self, forKey: .trainingWeekdays)
        level = try c.decode(Int.self, forKey: .level)
        day = try c.decode(Int.self, forKey: .day)
        consecutiveFailures = try c.decode(Int.self, forKey: .consecutiveFailures)
        sessionsSinceTest = try c.decode(Int.self, forKey: .sessionsSinceTest)
        nextIsTest = try c.decode(Bool.self, forKey: .nextIsTest)
        completed = try c.decode(Bool.self, forKey: .completed)
        startedAt = try c.decode(Date.self, forKey: .startedAt)
        lastSessionAt = try c.decodeIfPresent(Date.self, forKey: .lastSessionAt)
        lastTestMax = try c.decodeIfPresent(Int.self, forKey: .lastTestMax)
        bestSet = try c.decode(Int.self, forKey: .bestSet)
        estimatedMax = try c.decodeIfPresent(Int.self, forKey: .estimatedMax)
            ?? max(ProgramEngine.typicalMax(level: level), lastTestMax ?? 0)
        consecutiveHard = try c.decodeIfPresent(Int.self, forKey: .consecutiveHard) ?? 0
        restBonus = try c.decodeIfPresent(Int.self, forKey: .restBonus) ?? 0
        taperDue = try c.decodeIfPresent(Bool.self, forKey: .taperDue) ?? false
        afterTaper = try c.decodeIfPresent(Bool.self, forKey: .afterTaper) ?? false
    }
}

public enum ProgramOutcome: Sendable, Equatable {
    /// Séance réussie ; `skippedDay` si un jour a été sauté (séance facile et largement réussie).
    case advanced(skippedDay: Bool)
    /// Séance réussie mais difficile : on la refait pour consolider.
    case consolidate
    /// Séance à refaire.
    case repeatSession
    /// Retour en arrière (deux échecs nets, ou échec ressenti comme difficile).
    case steppedBack
    /// Séance d'affûtage faite : repos complet avant le test final.
    case tapered
    /// Test terminé : nouveau maximum.
    case tested(max: Int, level: Int)
    /// Objectif atteint.
    case completed(max: Int)

    public var message: String {
        switch self {
        case .advanced(true): "Séance réussie haut la main : vous sautez une étape !"
        case .advanced(false): "Séance réussie : on passe à la suite."
        case .consolidate: "Séance réussie mais difficile : on la refait pour consolider."
        case .repeatSession: "Séance presque réussie : on la refait la prochaine fois."
        case .steppedBack: "Séance trop dure : on allège un peu pour mieux repartir."
        case .tapered: "Séance légère faite : quelques jours de repos complet, puis le test final."
        case .tested(let max, _): "Test : \(max) pompes d'affilée. Séances recalculées sur ce maximum."
        case .completed(let max): "Objectif atteint : \(max) pompes d'affilée ! 🎉"
        }
    }
}

/// Programme calculé sur le maximum estimé.
///
/// Principes (voir README, « Programme ») :
/// - 4 séries sous le maximum puis 1 série jusqu'à l'échec (meilleur gain d'endurance) ;
/// - cycle de 3 séances d'intensité croissante, puis maximum estimé +7 %, +5 % puis +4 % selon le niveau
///   (les progrès ralentissent passé 40 puis 70 pompes) ;
/// - au moins 48 h entre deux séances (récupération), quels que soient les jours choisis ;
/// - objectif à portée : séance légère d'affûtage, 3 jours de repos complet, puis test final ;
/// - la série jusqu'à l'échec, mesurée, relève le maximum estimé dès qu'elle le dépasse ;
/// - le ressenti module la progression mais les pompes mesurées priment.
public enum ProgramEngine {
    public static let levelCount = 10
    /// Test de contrôle toutes les N séances (≈ 2 semaines à 3 séances par semaine).
    public static let sessionsBetweenTests = 6
    /// Sans séance depuis plus longtemps, un test est proposé à la reprise.
    public static let retestAfterDays = 14
    /// Hausse du maximum estimé à la fin d'un cycle de 3 séances réussi : les progrès ralentissent avec le niveau.
    public static func cycleGrowth(forMax m: Int) -> Double {
        switch m {
        case ..<40: 0.07
        case ..<70: 0.05
        default: 0.04
        }
    }
    /// Jours minimum entre deux séances du programme (2 = au moins 48 h, un jour de repos entre les deux).
    public static let minDaysBetweenSessions = 2
    /// Jours entre la séance d'affûtage et le test final (4 = 3 jours de repos complet).
    public static let daysBeforeFinalTest = 4
    /// Affûtage : 3 séries à 45 % du maximum, soit environ la moitié du volume d'une séance.
    public static let taperRatio = 0.45
    public static let taperSets = 3
    /// Baisse du maximum estimé quand on recule depuis le jour 1.
    public static let stepBackFactor = 0.93
    /// Série jusqu'à l'échec nettement au-dessus du minimum : progrès clair.
    public static let clearProgressRatio = 1.2

    /// Mini-séries des jours de repos : ≈ 40 % du maximum, 2 par jour, jamais jusqu'à la fatigue.
    public static let miniSetRatio = 0.4
    public static let miniSetsPerDay = 2

    public static func miniSet(_ state: ProgramState) -> PlannedSession {
        .mini(target: Int((Double(state.estimatedMax) * miniSetRatio).rounded()))
    }

    /// Pourcentage du maximum estimé pour chaque série, par jour du cycle. Dernière : minimum de la série max.
    public static let dayPercents: [[Double]] = [
        [0.50, 0.60, 0.45, 0.45, 0.70],
        [0.55, 0.65, 0.50, 0.50, 0.80],
        [0.60, 0.70, 0.55, 0.55, 0.90],
    ]

    /// Palier 1…10 selon le maximum d'affilée.
    public static func startingLevel(forMax max: Int) -> Int {
        let thresholds = [5, 10, 20, 25, 30, 40, 50, 60, 75]
        return 1 + thresholds.filter { max > $0 }.count
    }

    /// Maximum représentatif d'un palier (reprise d'un ancien programme).
    public static func typicalMax(level: Int) -> Int {
        let typical = [4, 8, 15, 23, 28, 35, 45, 55, 68, 85]
        return typical[min(max(level, 1), levelCount) - 1]
    }

    /// Repos entre les séries : 1 min jusqu'à 20 pompes, +15 s par tranche de 15, 2 min au plus.
    public static func restSeconds(forMax m: Int) -> Int {
        guard m > 20 else { return 60 }
        return min(120, 60 + 15 * Int((Double(m - 20) / 15).rounded(.up)))
    }

    public static func session(max m: Int, day: Int, restBonus: Int = 0) -> PlannedSession {
        let m = max(m, 1)
        let d = min(max(day, 1), 3)
        let percents = dayPercents[d - 1]
        let sets = percents.enumerated().map { i, p in
            SetPlan(target: max(1, Int((Double(m) * p).rounded())), isMax: i == percents.count - 1)
        }
        return PlannedSession(isTest: false, level: startingLevel(forMax: m), day: d, sets: sets,
                              restSeconds: restSeconds(forMax: m) + restBonus)
    }

    /// Prochaine séance du programme.
    public static func plannedSession(_ state: ProgramState) -> PlannedSession {
        if state.nextIsTest { return .test(level: state.level) }
        if state.taperDue { return .taper(max: state.estimatedMax, restSeconds: restSeconds(forMax: state.estimatedMax)) }
        return session(max: state.estimatedMax, day: state.day, restBonus: state.restBonus)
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

    /// Applique le résultat d'une séance : maximum estimé, progression, répétition, retour en arrière, test.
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
            s.consecutiveHard = 0
            s.restBonus = 0
            s.taperDue = false
            s.afterTaper = false
            if best >= s.goalReps {
                s.completed = true
                return (s, .completed(max: best))
            }
            s.estimatedMax = max(1, best)
            s.level = startingLevel(forMax: s.estimatedMax)
            s.day = 1
            return (s, .tested(max: best, level: s.level))
        }

        // Objectif atteint pendant une série « max » d'une séance normale.
        if let best = setReps.max(), best >= s.goalReps {
            s.completed = true
            return (s, .completed(max: best))
        }

        if plan.isTaper {
            s.taperDue = false
            s.afterTaper = true
            s.nextIsTest = true
            return (s, .tapered)
        }

        let reps = plan.sets.indices.map { $0 < setReps.count ? setReps[$0] : 0 }
        let allMet = zip(reps, plan.sets).allSatisfy { $0 >= $1.target }
        let bigMiss = zip(reps, plan.sets).contains { Double($0) < 0.8 * Double($1.target) }
        let lastSet = reps.last ?? 0
        let clearProgress = Double(lastSet) >= clearProgressRatio * Double(plan.sets.last?.target ?? 0)
        s.sessionsSinceTest += 1

        let outcome: ProgramOutcome
        if allMet {
            s.consecutiveFailures = 0
            if effort == .hard && !clearProgress {
                // Réussi mais dur : on consolide ; deux fois de suite, un peu plus de repos.
                s.consecutiveHard += 1
                if s.consecutiveHard >= 2 { s.restBonus = min(s.restBonus + 15, 30) }
                outcome = .consolidate
            } else {
                s.consecutiveHard = 0
                s.restBonus = 0
                let skip = effort == .easy && clearProgress
                advance(&s, by: skip ? 2 : 1)
                outcome = .advanced(skippedDay: skip)
            }
        } else {
            s.consecutiveHard = effort == .hard ? s.consecutiveHard + 1 : 0
            if bigMiss { s.consecutiveFailures += 1 }
            if (bigMiss && s.consecutiveFailures >= 2) || effort == .hard {
                stepBack(&s)
                s.consecutiveFailures = 0
                outcome = .steppedBack
            } else {
                outcome = .repeatSession
            }
        }

        // La série jusqu'à l'échec, mesurée, relève le maximum estimé (les chiffres priment sur le ressenti).
        s.estimatedMax = max(s.estimatedMax, lastSet)
        s.level = startingLevel(forMax: s.estimatedMax)

        // Prêt pour le test final : la prochaine série « max » viserait déjà l'objectif.
        // On passe d'abord par la séance légère d'affûtage, puis le repos, puis le test final.
        let nextMaxSet = session(max: s.estimatedMax, day: s.day).sets.last?.target ?? 0
        if nextMaxSet >= s.goalReps || s.estimatedMax >= s.goalReps {
            s.taperDue = true
        } else if s.sessionsSinceTest >= sessionsBetweenTests {
            s.nextIsTest = true
        }
        return (s, outcome)
    }

    /// Jour suivant du cycle ; après le jour 3, nouveau cycle avec un maximum estimé plus haut.
    private static func advance(_ s: inout ProgramState, by steps: Int) {
        for _ in 0..<steps {
            if s.day < 3 {
                s.day += 1
            } else {
                s.day = 1
                s.estimatedMax = max(s.estimatedMax + 1, Int((Double(s.estimatedMax) * (1 + cycleGrowth(forMax: s.estimatedMax))).rounded()))
            }
        }
    }

    private static func stepBack(_ s: inout ProgramState) {
        if s.day > 1 {
            s.day -= 1
        } else {
            s.estimatedMax = max(1, Int((Double(s.estimatedMax) * stepBackFactor).rounded()))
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

    /// Jour de la prochaine séance : aujourd'hui si elle est à faire, sinon le prochain jour d'entraînement
    /// à partir de demain (la séance du jour est déjà faite, ou ce n'est pas un jour d'entraînement).
    public static func nextSessionDay(_ state: ProgramState, now: Date, calendar: Calendar) -> Date {
        if isSessionDue(state, now: now, calendar: calendar) { return calendar.startOfDay(for: now) }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let from = max(tomorrow, earliestSessionDay(state, calendar: calendar) ?? tomorrow)
        return nextTrainingDay(from: from, weekdays: state.trainingWeekdays, calendar: calendar)
    }

    // MARK: - Projection

    /// Projection du programme si chaque séance est réussie tout juste (ressenti « Correct »).
    /// Les tests de contrôle sont supposés confirmer le maximum estimé ; le dernier élément est le test
    /// final quand l'objectif est à portée dans la limite de `limit` séances.
    public static func projection(_ state: ProgramState, now: Date, calendar: Calendar, limit: Int = 150) -> [ProjectedSession] {
        guard !state.completed else { return [] }
        var s = state
        var out: [ProjectedSession] = []
        var day = nextSessionDay(state, now: now, calendar: calendar)
        while out.count < limit {
            let plan = plannedSession(s)
            let reps: [Int]
            if plan.isTest {
                reps = [s.estimatedMax]
            } else {
                reps = plan.sets.map(\.target)
            }
            let (next, outcome) = apply(setReps: reps, effort: plan.isTest ? nil : .ok, to: s, at: day)
            var completes = false
            if case .completed = outcome { completes = true }
            out.append(ProjectedSession(date: day, plan: plan, estimatedMax: s.estimatedMax, isFinalTest: plan.isTest && completes))
            if completes || next.completed { break }
            s = next
            day = nextSessionDay(s, now: day, calendar: calendar)
        }
        return out
    }

    /// Une séance du programme est-elle à faire aujourd'hui ?
    public static func isSessionDue(_ state: ProgramState, now: Date, calendar: Calendar) -> Bool {
        guard !state.completed, isTrainingDay(now, weekdays: state.trainingWeekdays, calendar: calendar) else { return false }
        if let earliest = earliestSessionDay(state, calendar: calendar), calendar.startOfDay(for: now) < earliest { return false }
        return true
    }

    /// Écart minimum, en jours, entre la dernière séance et la suivante.
    public static func requiredGap(_ state: ProgramState) -> Int {
        state.afterTaper ? daysBeforeFinalTest : minDaysBetweenSessions
    }

    /// Premier jour possible pour la prochaine séance (récupération après la dernière), nil sans séance passée.
    public static func earliestSessionDay(_ state: ProgramState, calendar: Calendar) -> Date? {
        guard let last = state.lastSessionAt else { return nil }
        return calendar.date(byAdding: .day, value: requiredGap(state), to: calendar.startOfDay(for: last))
    }

    /// Repos complet aujourd'hui : veille d'un test (ou repos d'avant test final), pas de mini-séries.
    public static func isFullRestDay(_ state: ProgramState) -> Bool {
        state.nextIsTest
    }
}
