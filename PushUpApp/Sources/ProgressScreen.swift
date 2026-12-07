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
