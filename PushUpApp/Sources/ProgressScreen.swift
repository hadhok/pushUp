import Charts
import PushUpCore
import SwiftData
import SwiftUI

/// Onglet « Progrès » : 14 jours, 3 records, défi du mois, badges, historique.
struct ProgressScreen: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \WorkoutSession.startedAt, order: .reverse) private var sessions: [WorkoutSession]
    @AppStorage(SettingsKey.dailyGoal) private var goal = Defaults.dailyGoal

    private var calendar: Calendar { .app }
    private var entries: [StatEntry] { sessions.map(\.statEntry) }
    private var totals: [Date: Int] { PushUpStats.dailyTotals(entries, calendar: calendar) }

    /// Séances groupées par jour, du plus récent au plus ancien.
    private var sessionsByDay: [(day: Date, sessions: [WorkoutSession])] {
        let groups = Dictionary(grouping: sessions) { calendar.startOfDay(for: $0.startedAt) }
        return groups.keys.sorted(by: >).map { ($0, groups[$0] ?? []) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section { overview }
                Section {
                    NavigationLink {
                        MonthCalendarView()
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Calendrier du mois")
                                    .font(.headline)
                                Text(monthLine)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "calendar")
                                .foregroundStyle(Color.accentOrange)
                        }
                        .padding(.vertical, 4)
                    }
                }
                if let challenge = monthlyChallenge {
                    Section { MonthlyChallengeCard(challenge: challenge) }
                }
                Section { badgesRow }

                if sessions.isEmpty {
                    Section {
                        ContentUnavailableView(
                            "Aucune séance",
                            systemImage: "figure.strengthtraining.functional",
                            description: Text("Vos séances apparaîtront ici.")
                        )
                    }
                } else {
                    ForEach(sessionsByDay, id: \.day) { group in
                        Section {
                            ForEach(group.sessions) { session in
                                NavigationLink {
                                    SessionDetailView(session: session)
                                } label: {
                                    SessionRow(session: session)
                                }
                            }
                            .onDelete { offsets in delete(offsets.map { group.sessions[$0] }) }
                        } header: {
                            HStack {
                                Text(dayTitle(group.day))
                                Spacer()
                                Text("\(group.sessions.map(\.count).reduce(0, +)) pompes")
                            }
                        }
                    }
                }
            }
            .navigationTitle("Progrès")
        }
    }

    private var monthLine: String {
        let summary = PushUpStats.monthSummary(totals: totals, month: Date(), goal: goal, today: Date(), calendar: calendar)
        let month = Date().formatted(.dateTime.month(.wide))
        return "\(month.prefix(1).uppercased() + month.dropFirst()) : \(summary.total.formatted()) pompes, objectif atteint \(summary.goalDays) j sur \(summary.elapsedDays)"
    }

    private func dayTitle(_ day: Date) -> String {
        if calendar.isDateInToday(day) { return "Aujourd'hui" }
        if calendar.isDateInYesterday(day) { return "Hier" }
        return day.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    // MARK: - 14 jours et records

    private var overview: some View {
        let days = PushUpStats.lastDays(14, totals: totals, today: Date(), calendar: calendar)
        let average = days.map(\.total).reduce(0, +) / max(days.count, 1)
        let records = PushUpStats.records(entries, totals: totals)
        let streak = PushUpStats.streak(totals: totals, goal: goal, today: Date(), calendar: calendar)
        let bestSet = sessions.map(\.bestSet).max() ?? 0
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("14 derniers jours")
                    .font(.headline)
                Spacer()
                Text("moy. \(average) / jour")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Chart {
                ForEach(days) { day in
                    BarMark(x: .value("Jour", day.day, unit: .day), y: .value("Pompes", day.total))
                        .foregroundStyle(day.total >= goal ? Color.ringOrange : Color.ringOrange.opacity(0.4))
                        .cornerRadius(3)
                }
                RuleMark(y: .value("Objectif", goal))
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 3)) { _ in
                    AxisValueLabel(format: .dateTime.day().month(.narrow))
                }
            }
            .frame(height: 130)
            HStack {
                StatColumn(value: records.totalPushUps.formatted(), label: "au total")
                StatColumn(value: "\(bestSet)", label: "record d'affilée")
                StatColumn(value: "\(streak.best) j", label: "meilleure série", flameStreak: streak.best)
            }
        }
        .padding(.vertical, 6)
    }

    // MARK: - Défi et badges

    private var monthlyChallenge: Challenge? {
        ChallengeEngine.current(sessions.map(\.badgeRecord), goal: goal, today: Date(), calendar: calendar)
            .first { $0.kind == .monthlyVolume }
    }

    private var badgesRow: some View {
        let statuses = BadgeCenter.evaluate(sessions)
        let unlocked = statuses.filter(\.isUnlocked)
        let next = statuses.filter { !$0.isUnlocked }.max { $0.progress < $1.progress }
        return NavigationLink {
            BadgesView()
        } label: {
            HStack(spacing: 12) {
                HStack(spacing: -12) {
                    ForEach(Array(unlocked.suffix(3).enumerated()), id: \.offset) { _, status in
                        BadgeMedal(badge: status.badge, size: 36)
                            .overlay(Circle().stroke(Color(.secondarySystemGroupedBackground), lineWidth: 2))
                    }
                    if unlocked.isEmpty, let next {
                        BadgeMedal(badge: next.badge, unlocked: false, size: 36)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Défis et badges")
                        .font(.headline)
                    Text("\(unlocked.count) sur \(statuses.count)" + (next.map { " · prochain : \($0.badge.title)" } ?? ""))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func delete(_ items: [WorkoutSession]) {
        for item in items { context.delete(item) }
        try? context.save()
    }
}

private struct StatColumn: View {
    let value: String
    let label: String
    /// Flamme fixe (un record est un souvenir : pas d'animation).
    var flameStreak: Int? = nil

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                if let flameStreak { FlameView(streak: flameStreak, height: 16, animated: false) }
                Text(value)
                    .font(.title3.bold())
                    .monospacedDigit()
            }
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct MonthlyChallengeCard: View {
    let challenge: Challenge

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Défi du mois")
                    .font(.headline)
                Spacer()
                if challenge.isCompleted {
                    Label("Réussi", systemImage: "checkmark.seal.fill")
                        .font(.subheadline.bold())
                        .foregroundStyle(.green)
                }
            }
            HStack {
                Text("\(challenge.target.formatted()) pompes en \(challenge.period.start.formatted(.dateTime.month(.wide)))")
                Spacer()
                Text("\(challenge.value.formatted()) / \(challenge.target.formatted())")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .font(.subheadline)
            ProgressView(value: challenge.progress)
                .tint(challenge.isCompleted ? .green : Color.ringOrange)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}


// MARK: - Calendrier du mois

/// Vue d'un mois : total, quelques chiffres, et un anneau par jour (plein quand l'objectif est atteint).
struct MonthCalendarView: View {
    @Query(sort: \WorkoutSession.startedAt, order: .reverse) private var sessions: [WorkoutSession]
    @AppStorage(SettingsKey.dailyGoal) private var goal = Defaults.dailyGoal
    @State private var month = Calendar.app.dateInterval(of: .month, for: Date())?.start ?? Date()

    private var calendar: Calendar { .app }
    private var totals: [Date: Int] { PushUpStats.dailyTotals(sessions.map(\.statEntry), calendar: calendar) }
    private var currentMonth: Date { calendar.dateInterval(of: .month, for: Date())?.start ?? Date() }
    private var firstMonth: Date {
        let first = sessions.last?.startedAt ?? Date()
        return calendar.dateInterval(of: .month, for: first)?.start ?? currentMonth
    }

    private var monthSessions: [WorkoutSession] {
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return [] }
        return sessions.filter { interval.contains($0.startedAt) && $0.count > 0 }
    }

    var body: some View {
        let summary = PushUpStats.monthSummary(totals: totals, month: month, goal: goal, today: Date(), calendar: calendar)
        let streak = PushUpStats.streak(totals: totals, goal: goal, today: Date(), calendar: calendar)
        ScrollView {
            VStack(spacing: 18) {
                header(summary)
                stats(summary)
                grid(jokers: Set(streak.jokerDays))
                legend
            }
            .padding(20)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Calendrier")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func header(_ summary: MonthSummary) -> some View {
        let title = month.formatted(.dateTime.month(.wide).year())
        return VStack(spacing: 6) {
            HStack {
                Button { shift(-1) } label: {
                    Image(systemName: "chevron.left").font(.headline).frame(width: 44, height: 44)
                }
                .disabled(month <= firstMonth)
                .accessibilityLabel("Mois précédent")
                Spacer()
                Text(title.prefix(1).uppercased() + title.dropFirst())
                    .font(.headline)
                Spacer()
                Button { shift(1) } label: {
                    Image(systemName: "chevron.right").font(.headline).frame(width: 44, height: 44)
                }
                .disabled(month >= currentMonth)
                .accessibilityLabel("Mois suivant")
            }
            .tint(Color.accentOrange)
            Text("\(summary.total.formatted()) pompes")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .monospacedDigit()
            Text(summary.activeDays > 0 ? "moy. \(summary.averagePerActiveDay) par jour d'entraînement" : "Aucune pompe ce mois-ci")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private func stats(_ summary: MonthSummary) -> some View {
        let duration = monthSessions.map(\.duration).reduce(0, +)
        return HStack {
            MonthStat(symbol: "figure.strengthtraining.functional", value: "\(monthSessions.count)", label: "séances")
            MonthStat(symbol: "trophy", value: "\(summary.bestDay?.total ?? 0)", label: "meilleur jour")
            MonthStat(symbol: "flag.checkered", value: "\(summary.goalDays) / \(summary.elapsedDays)", label: "objectifs")
            MonthStat(symbol: "clock", value: durationText(duration), label: "d'effort")
        }
        .padding(.vertical, 12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private func grid(jokers: Set<Date>) -> some View {
        let cells = PushUpStats.monthGrid(containing: month, calendar: calendar)
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let ordered = (0..<7).map { symbols[(calendar.firstWeekday - 1 + $0) % 7] }
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
        let today = calendar.startOfDay(for: Date())
        return VStack(spacing: 10) {
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(Array(ordered.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    if let day {
                        DayRing(
                            day: calendar.component(.day, from: day),
                            total: totals[day] ?? 0,
                            goal: goal,
                            isToday: day == today,
                            isFuture: day > today,
                            joker: jokers.contains(day)
                        )
                    } else {
                        Color.clear.frame(height: 58)
                    }
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private var legend: some View {
        HStack(spacing: 16) {
            Label("objectif atteint", systemImage: "circle.fill")
                .foregroundStyle(Color.accentOrange)
            Label("joker", systemImage: "shield.fill")
                .foregroundStyle(.blue)
        }
        .font(.caption)
        .labelStyle(.titleAndIcon)
    }

    private func shift(_ months: Int) {
        if let next = calendar.date(byAdding: .month, value: months, to: month) {
            month = min(max(next, firstMonth), currentMonth)
        }
    }

    private func durationText(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        return minutes >= 60 ? "\(minutes / 60) h \(String(format: "%02d", minutes % 60))" : "\(minutes) min"
    }
}

private struct MonthStat: View {
    let symbol: String
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .foregroundStyle(Color.accentOrange)
            Text(value)
                .font(.headline)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Un jour du calendrier : anneau rempli selon l'objectif, disque plein quand il est atteint.
private struct DayRing: View {
    let day: Int
    let total: Int
    let goal: Int
    let isToday: Bool
    let isFuture: Bool
    let joker: Bool

    private var progress: Double { min(1, Double(total) / Double(max(goal, 1))) }
    private var done: Bool { total >= max(goal, 1) }

    var body: some View {
        VStack(spacing: 3) {
            Text("\(day)")
                .font(.caption2.weight(isToday ? .heavy : .medium))
                .foregroundStyle(isToday ? Color.accentOrange : .secondary)
            ZStack {
                if done {
                    Circle().fill(Color.accentOrange)
                } else {
                    Circle().stroke(Color(.systemFill), lineWidth: 4)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(Color.ringOrange, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                if joker && !done {
                    Image(systemName: "shield.fill")
                        .font(.caption)
                        .foregroundStyle(.blue)
                } else if total > 0 {
                    Text("\(total)")
                        .font(.caption.bold())
                        .monospacedDigit()
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                        .padding(.horizontal, 3)
                        .foregroundStyle(done ? Color.white : Color.primary)
                }
            }
            .frame(width: 40, height: 40)
            .overlay {
                if isToday { Circle().stroke(Color.accentOrange, lineWidth: 1.5).padding(-4) }
            }
        }
        .opacity(isFuture ? 0.35 : 1)
        .frame(height: 58)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(day) : \(total) pompes\(done ? ", objectif atteint" : joker ? ", protégé par un joker" : "")")
    }
}
