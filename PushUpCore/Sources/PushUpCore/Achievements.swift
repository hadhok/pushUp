import Foundation

// MARK: - Badges

/// Une séance, réduite à ce qu'il faut pour les badges.
public struct BadgeRecord: Sendable, Equatable {
    public var date: Date
    public var count: Int
    /// Plus grande série de la séance (0 pour une saisie manuelle).
    public var bestSet: Int
    public var programLevel: Int?

    public init(date: Date, count: Int, bestSet: Int, programLevel: Int? = nil) {
        self.date = date
        self.count = count
        self.bestSet = bestSet
        self.programLevel = programLevel
    }
}

public struct Badge: Sendable, Equatable, Identifiable, Hashable {
    public enum Category: String, Sendable, CaseIterable {
        case total, set, day, streak, program, special

        public var title: String {
            switch self {
            case .total: "Cumul"
            case .set: "D'affilée"
            case .day: "En une journée"
            case .streak: "Régularité"
            case .program: "Programme"
            case .special: "Spéciaux"
            }
        }
    }

    public var id: String
    public var category: Category
    public var title: String
    public var detail: String
    /// Symbole SF Symbols.
    public var symbol: String
    /// Valeur à atteindre (pompes, jours, niveau…), 1 pour les badges oui/non.
    public var target: Int
}

public struct BadgeStatus: Sendable, Equatable, Identifiable {
    public var badge: Badge
    public var unlockedAt: Date?
    /// Valeur actuelle (plafonnée à la cible).
    public var value: Int
    public var id: String { badge.id }
    public var isUnlocked: Bool { unlockedAt != nil }
    public var progress: Double { Double(value) / Double(max(badge.target, 1)) }
}

public enum BadgeEngine {
    public static let earlyHour = 7
    public static let lateHour = 22
    /// Pompes minimum d'une séance pour les badges d'horaire.
    public static let minimumForTimeBadges = 10

    public static let all: [Badge] = {
        var badges: [Badge] = [
            Badge(id: "first", category: .total, title: "Premier pas", detail: "Une première pompe enregistrée", symbol: "figure.walk", target: 1),
        ]
        let totals: [(Int, String)] = [(100, "Centurion"), (500, "Cinq cents"), (1_000, "Mille bras"), (2_500, "Infatigable"),
                                       (5_000, "Machine"), (10_000, "Légende"), (25_000, "Titan")]
        badges += totals.map { Badge(id: "total.\($0.0)", category: .total, title: $0.1, detail: "\($0.0) pompes au total", symbol: "sum", target: $0.0) }
        let sets: [(Int, String)] = [(10, "Échauffé"), (20, "Solide"), (30, "Costaud"), (50, "Demi-cent"), (75, "Acier"), (100, "Cent d'affilée")]
        badges += sets.map { Badge(id: "set.\($0.0)", category: .set, title: $0.1, detail: "\($0.0) pompes d'affilée", symbol: "bolt.fill", target: $0.0) }
        let days: [(Int, String)] = [(100, "Journée à 100"), (200, "Double cent"), (300, "Spartiate"), (500, "Journée folle")]
        badges += days.map { Badge(id: "day.\($0.0)", category: .day, title: $0.1, detail: "\($0.0) pompes en une journée", symbol: "sun.max.fill", target: $0.0) }
        let streaks: [(Int, String)] = [(3, "Lancé"), (7, "Une semaine"), (14, "Deux semaines"), (30, "Un mois"), (60, "Deux mois"),
                                        (100, "Cent jours"), (365, "Une année")]
        badges += streaks.map { Badge(id: "streak.\($0.0)", category: .streak, title: $0.1, detail: "Objectif atteint \($0.0) jours de suite", symbol: "flame.fill", target: $0.0) }
        let levels: [(Int, String)] = [(3, "En route"), (5, "À mi-chemin"), (8, "Confirmé"), (10, "Sommet")]
        badges += levels.map { Badge(id: "level.\($0.0)", category: .program, title: $0.1, detail: "Niveau \($0.0) du programme", symbol: "chart.line.uptrend.xyaxis", target: $0.0) }
        badges += [
            Badge(id: "program.done", category: .program, title: "Objectif atteint", detail: "Un programme mené jusqu'au bout", symbol: "trophy.fill", target: 1),
            Badge(id: "early", category: .special, title: "Lève-tôt", detail: "\(minimumForTimeBadges) pompes ou plus avant \(earlyHour) h", symbol: "sunrise.fill", target: 1),
            Badge(id: "late", category: .special, title: "Oiseau de nuit", detail: "\(minimumForTimeBadges) pompes ou plus après \(lateHour) h", symbol: "moon.stars.fill", target: 1),
            Badge(id: "perfectWeek", category: .special, title: "Semaine parfaite", detail: "Objectif atteint les 7 jours d'une semaine", symbol: "calendar.badge.checkmark", target: 1),
        ]
        return badges
    }()

    /// Rejoue l'historique pour dater le déblocage de chaque badge.
    /// `programCompletions` : dates où un programme a été terminé.
    public static func evaluate(
        _ records: [BadgeRecord], goal: Int, programCompletions: [Date] = [], calendar: Calendar
    ) -> [BadgeStatus] {
        let sorted = records.filter { $0.count > 0 }.sorted { $0.date < $1.date }
        let goal = max(1, goal)

        var reached: [String: Date] = [:]
        func reach(_ id: String, _ date: Date) { if reached[id] == nil { reached[id] = date } }

        var total = 0
        var bestSet = 0
        var bestDay = 0
        var maxLevel = 0
        var dayTotals: [Date: Int] = [:]
        /// Instant où l'objectif du jour a été atteint, par jour.
        var goalReachedAt: [Date: Date] = [:]

        for r in sorted {
            total += r.count
            bestSet = max(bestSet, r.bestSet)
            let day = calendar.startOfDay(for: r.date)
            let before = dayTotals[day] ?? 0
            let after = before + r.count
            dayTotals[day] = after
            bestDay = max(bestDay, after)
            if before < goal && after >= goal { goalReachedAt[day] = r.date }
            if let level = r.programLevel { maxLevel = max(maxLevel, level) }

            for badge in all {
                switch badge.category {
                case .total where total >= badge.target: reach(badge.id, r.date)
                case .set where bestSet >= badge.target: reach(badge.id, r.date)
                case .day where after >= badge.target: reach(badge.id, r.date)
                case .program where badge.id.hasPrefix("level.") && maxLevel >= badge.target: reach(badge.id, r.date)
                default: break
                }
            }
            let hour = calendar.component(.hour, from: r.date)
            if r.count >= minimumForTimeBadges {
                if hour < earlyHour { reach("early", r.date) }
                if hour >= lateHour { reach("late", r.date) }
            }
        }

        // Régularité : série (avec jokers) calculée à chaque jour où l'objectif est atteint.
        var bestStreak = 0
        let goalDays = goalReachedAt.keys.sorted()
        for day in goalDays {
            let upToDay = dayTotals.filter { $0.key <= day }
            let streak = PushUpStats.streak(totals: upToDay, goal: goal, today: day, calendar: calendar).current
            bestStreak = max(bestStreak, streak)
            for badge in all where badge.category == .streak && streak >= badge.target {
                reach(badge.id, goalReachedAt[day] ?? day)
            }
        }

        // Semaine parfaite : les 7 jours d'une même semaine.
        var weeks: [Date: [Date]] = [:]
        for day in goalDays {
            if let week = calendar.dateInterval(of: .weekOfYear, for: day)?.start { weeks[week, default: []].append(day) }
        }
        if let firstPerfect = weeks.filter({ $0.value.count >= 7 }).keys.min(),
           let lastDay = weeks[firstPerfect]?.max(), let date = goalReachedAt[lastDay] {
            reach("perfectWeek", date)
        }

        if let done = programCompletions.min() { reach("program.done", done) }

        return all.map { badge in
            let value: Int
            switch badge.category {
            case .total: value = total
            case .set: value = bestSet
            case .day: value = bestDay
            case .streak: value = bestStreak
            case .program: value = badge.id == "program.done" ? (programCompletions.isEmpty ? 0 : 1) : maxLevel
            case .special: value = reached[badge.id] == nil ? 0 : 1
            }
            return BadgeStatus(badge: badge, unlockedAt: reached[badge.id], value: min(value, badge.target))
        }
    }
}

// MARK: - Défis

public struct Challenge: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable { case weeklyRegularity, monthlyVolume, monthlyRecord }

    public var kind: Kind
    public var title: String
    public var detail: String
    public var symbol: String
    public var period: DateInterval
    public var target: Int
    public var value: Int
    public var id: String { "\(kind.rawValue).\(period.start.timeIntervalSince1970)" }
    public var isCompleted: Bool { value >= target }
    public var progress: Double { min(1, Double(value) / Double(max(target, 1))) }
}

/// Défis du moment, recalculés à partir de l'historique (rien n'est enregistré).
public enum ChallengeEngine {
    public static let regularityDays = 5

    /// Volume mensuel proposé : environ 20 jours d'objectif, arrondi à la centaine.
    public static func monthlyTarget(goal: Int) -> Int {
        max(300, Int((Double(goal * 20) / 100).rounded(.up)) * 100)
    }

    /// Défis de la semaine et du mois contenant `today`.
    public static func current(_ records: [BadgeRecord], goal: Int, today: Date, calendar: Calendar) -> [Challenge] {
        var result: [Challenge] = []
        let goal = max(1, goal)
        let totals = PushUpStats.dailyTotals(records.map { StatEntry(date: $0.date, count: $0.count) }, calendar: calendar)

        if let week = calendar.dateInterval(of: .weekOfYear, for: today) {
            let days = totals.filter { week.holds($0.key) && $0.value >= goal }.count
            result.append(Challenge(
                kind: .weeklyRegularity, title: "Régularité de la semaine",
                detail: "Atteindre l'objectif du jour \(regularityDays) jours cette semaine", symbol: "calendar",
                period: week, target: regularityDays, value: days
            ))
        }
        if let month = calendar.dateInterval(of: .month, for: today) {
            result.append(monthlyVolume(totals: totals, goal: goal, month: month))
            let before = records.filter { $0.date < month.start }.map(\.bestSet).max() ?? 0
            if before > 0 {
                let thisMonth = records.filter { month.holds($0.date) }.map(\.bestSet).max() ?? 0
                result.append(Challenge(
                    kind: .monthlyRecord, title: "Nouveau record",
                    detail: "Battre votre record de \(before) pompes d'affilée ce mois-ci", symbol: "bolt.fill",
                    period: month, target: before + 1, value: thisMonth
                ))
            }
        }
        return result
    }

    /// Défis de volume des mois précédents (le plus récent d'abord), depuis le premier mois d'activité.
    public static func pastMonths(_ records: [BadgeRecord], goal: Int, today: Date, calendar: Calendar, limit: Int = 12) -> [Challenge] {
        guard let first = records.map(\.date).min(),
              let current = calendar.dateInterval(of: .month, for: today) else { return [] }
        let totals = PushUpStats.dailyTotals(records.map { StatEntry(date: $0.date, count: $0.count) }, calendar: calendar)
        var result: [Challenge] = []
        var start = current.start
        for _ in 0..<limit {
            guard let previous = calendar.date(byAdding: .month, value: -1, to: start),
                  let month = calendar.dateInterval(of: .month, for: previous), month.end > first else { break }
            result.append(monthlyVolume(totals: totals, goal: goal, month: month))
            start = month.start
        }
        return result
    }

    private static func monthlyVolume(totals: [Date: Int], goal: Int, month: DateInterval) -> Challenge {
        let total = totals.filter { month.holds($0.key) }.map(\.value).reduce(0, +)
        let target = monthlyTarget(goal: goal)
        return Challenge(
            kind: .monthlyVolume, title: "Défi du mois",
            detail: "\(target) pompes dans le mois", symbol: "mountain.2.fill",
            period: month, target: target, value: total
        )
    }
}

extension DateInterval {
    /// Comme `contains`, mais la fin est exclue (le premier jour du mois suivant n'en fait pas partie).
    func holds(_ date: Date) -> Bool { date >= start && date < end }
}
