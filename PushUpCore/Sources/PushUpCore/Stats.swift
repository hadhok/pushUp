import Foundation

/// Une séance, réduite à ce qu'il faut pour les statistiques.
public struct StatEntry: Sendable, Equatable {
    public var date: Date
    public var count: Int

    public init(date: Date, count: Int) {
        self.date = date
        self.count = count
    }
}

public struct DayTotal: Sendable, Equatable, Identifiable {
    /// Début du jour (ou de la semaine) dans le calendrier utilisé.
    public var day: Date
    public var total: Int
    public var id: Date { day }

    public init(day: Date, total: Int) {
        self.day = day
        self.total = total
    }
}

/// Série de jours consécutifs avec l'objectif atteint (§7.2–7.3 des specs).
public struct StreakInfo: Sendable, Equatable {
    /// Jours consécutifs où l'objectif est atteint (aujourd'hui inclus s'il est déjà atteint).
    public var current: Int
    /// Plus longue série jamais réalisée.
    public var best: Int
    /// Jokers en réserve (1 gagné tous les 7 jours de série, 2 au maximum).
    public var jokers: Int
    /// Objectif atteint aujourd'hui ?
    public var todayDone: Bool
    /// Jours manqués couverts par un joker.
    public var jokerDays: [Date]
}

public struct Records: Sendable, Equatable {
    public var totalPushUps: Int
    public var sessionCount: Int
    public var bestSession: Int
    public var bestDay: DayTotal?
    public var activeDays: Int
}

/// Bilan d'un mois (vue calendrier).
public struct MonthSummary: Sendable, Equatable {
    public var total: Int
    public var activeDays: Int
    /// Jours où l'objectif du jour est atteint.
    public var goalDays: Int
    /// Jours du mois déjà passés (aujourd'hui inclus).
    public var elapsedDays: Int
    public var bestDay: DayTotal?
    public var averagePerActiveDay: Int
}

public enum PushUpStats {
    public static let jokerEvery = 7
    public static let maxJokers = 2

    /// Totaux par jour (clé = début du jour).
    public static func dailyTotals(_ entries: [StatEntry], calendar: Calendar) -> [Date: Int] {
        var totals: [Date: Int] = [:]
        for e in entries where e.count > 0 {
            totals[calendar.startOfDay(for: e.date), default: 0] += e.count
        }
        return totals
    }

    public static func total(on day: Date, _ totals: [Date: Int], calendar: Calendar) -> Int {
        totals[calendar.startOfDay(for: day)] ?? 0
    }

    /// Les `count` derniers jours, du plus ancien à aujourd'hui (jours vides inclus).
    public static func lastDays(_ count: Int, totals: [Date: Int], today: Date, calendar: Calendar) -> [DayTotal] {
        let start = calendar.startOfDay(for: today)
        return (0..<count).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: start) else { return nil }
            return DayTotal(day: day, total: totals[day] ?? 0)
        }
    }

    /// Les jours de la semaine en cours (selon `calendar.firstWeekday`), jours futurs inclus.
    public static func currentWeek(totals: [Date: Int], today: Date, calendar: Calendar) -> [DayTotal] {
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: today) else { return [] }
        return (0..<7).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: interval.start) else { return nil }
            let start = calendar.startOfDay(for: day)
            return DayTotal(day: start, total: totals[start] ?? 0)
        }
    }

    /// Totaux des `count` dernières semaines, de la plus ancienne à la semaine en cours.
    public static func lastWeeks(_ count: Int, totals: [Date: Int], today: Date, calendar: Calendar) -> [DayTotal] {
        guard let current = calendar.dateInterval(of: .weekOfYear, for: today)?.start else { return [] }
        var weekly: [Date: Int] = [:]
        for (day, total) in totals {
            if let week = calendar.dateInterval(of: .weekOfYear, for: day)?.start {
                weekly[week, default: 0] += total
            }
        }
        return (0..<count).reversed().compactMap { offset in
            guard let week = calendar.date(byAdding: .weekOfYear, value: -offset, to: current) else { return nil }
            return DayTotal(day: week, total: weekly[week] ?? 0)
        }
    }

    /// Calcule la série en parcourant les jours depuis le premier jour d'activité jusqu'à aujourd'hui.
    /// Un jour manqué (hors aujourd'hui) consomme un joker s'il y en a, sinon remet la série à zéro.
    /// Aujourd'hui, tant que l'objectif n'est pas atteint, ne casse pas la série.
    /// Simplification : l'objectif actuel s'applique à tous les jours passés.
    public static func streak(totals: [Date: Int], goal: Int, today: Date, calendar: Calendar) -> StreakInfo {
        let todayStart = calendar.startOfDay(for: today)
        let goal = max(1, goal)
        let todayDone = (totals[todayStart] ?? 0) >= goal
        guard let first = totals.filter({ $0.value >= goal }).keys.min(), first <= todayStart else {
            return StreakInfo(current: 0, best: 0, jokers: 0, todayDone: todayDone, jokerDays: [])
        }

        var current = 0
        var best = 0
        var jokers = 0
        var daysSinceJoker = 0
        var jokerDays: [Date] = []
        var day = first
        while day < todayStart {
            if (totals[day] ?? 0) >= goal {
                current += 1
                daysSinceJoker += 1
                if daysSinceJoker >= jokerEvery {
                    daysSinceJoker = 0
                    jokers = min(maxJokers, jokers + 1)
                }
            } else if jokers > 0 {
                jokers -= 1
                jokerDays.append(day)
            } else {
                current = 0
                daysSinceJoker = 0
                jokerDays = []
            }
            best = max(best, current)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = calendar.startOfDay(for: next)
        }
        if todayDone {
            current += 1
            daysSinceJoker += 1
            if daysSinceJoker >= jokerEvery { jokers = min(maxJokers, jokers + 1) }
        }
        best = max(best, current)
        return StreakInfo(current: current, best: best, jokers: jokers, todayDone: todayDone, jokerDays: jokerDays)
    }

    /// Cases d'un calendrier mensuel : `nil` pour les cases vides avant le 1er (selon `calendar.firstWeekday`),
    /// puis le début de chaque jour du mois.
    public static func monthGrid(containing date: Date, calendar: Calendar) -> [Date?] {
        guard let month = calendar.dateInterval(of: .month, for: date),
              let days = calendar.range(of: .day, in: .month, for: date) else { return [] }
        let weekday = calendar.component(.weekday, from: month.start)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: leading)
        for offset in 0..<days.count {
            if let day = calendar.date(byAdding: .day, value: offset, to: month.start) {
                cells.append(calendar.startOfDay(for: day))
            }
        }
        return cells
    }

    /// Bilan d'un mois : jours passés seulement (aujourd'hui inclus).
    public static func monthSummary(totals: [Date: Int], month date: Date, goal: Int, today: Date, calendar: Calendar) -> MonthSummary {
        let todayStart = calendar.startOfDay(for: today)
        let days = monthGrid(containing: date, calendar: calendar).compactMap { $0 }.filter { $0 <= todayStart }
        let values = days.map { totals[$0] ?? 0 }
        let active = values.filter { $0 > 0 }
        let best = zip(days, values).filter { $0.1 > 0 }.max { $0.1 < $1.1 }.map { DayTotal(day: $0.0, total: $0.1) }
        return MonthSummary(
            total: values.reduce(0, +),
            activeDays: active.count,
            goalDays: values.filter { $0 >= max(1, goal) }.count,
            elapsedDays: days.count,
            bestDay: best,
            averagePerActiveDay: active.isEmpty ? 0 : active.reduce(0, +) / active.count
        )
    }

    public static func records(_ entries: [StatEntry], totals: [Date: Int]) -> Records {
        let best = totals.max { $0.value < $1.value }.map { DayTotal(day: $0.key, total: $0.value) }
        return Records(
            totalPushUps: entries.map(\.count).reduce(0, +),
            sessionCount: entries.filter { $0.count > 0 }.count,
            bestSession: entries.map(\.count).max() ?? 0,
            bestDay: best,
            activeDays: totals.values.filter { $0 > 0 }.count
        )
    }
}
