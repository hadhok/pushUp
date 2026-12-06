import Charts
import PushUpCore
import SwiftData
import SwiftUI

/// Onglet « Progrès » (§4.5) : graphiques, records, historique.
struct ProgressScreen: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \WorkoutSession.startedAt, order: .reverse) private var sessions: [WorkoutSession]
    @AppStorage(SettingsKey.dailyGoal) private var goal = Defaults.dailyGoal
    @State private var range: ChartRange = .days

    enum ChartRange: String, CaseIterable, Identifiable {
        case days = "14 jours"
        case weeks = "12 semaines"
        var id: String { rawValue }
    }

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
                Section {
                    Picker("Période", selection: $range) {
                        ForEach(ChartRange.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    chart
                        .frame(height: 220)
                        .padding(.vertical, 8)
                }

                Section("Records") {
                    recordsGrid
                }

                Section {
                    ChallengesSection(challenges: ChallengeEngine.current(sessions.map(\.badgeRecord), goal: goal, today: Date(), calendar: calendar))
                    NavigationLink {
                        BadgesView()
                    } label: {
                        let unlocked = BadgeCenter.evaluate(sessions).filter(\.isUnlocked).count
                        Label("Badges : \(unlocked) / \(BadgeEngine.all.count)", systemImage: "medal.fill")
                    }
                } header: {
                    Text("Défis et badges")
                }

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
                                Text(group.day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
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

    // MARK: - Graphique

    @ViewBuilder
    private var chart: some View {
        switch range {
        case .days:
            let days = PushUpStats.lastDays(14, totals: totals, today: Date(), calendar: calendar)
            Chart {
                ForEach(days) { day in
                    BarMark(x: .value("Jour", day.day, unit: .day), y: .value("Pompes", day.total))
                        .foregroundStyle(day.total >= goal ? Color.orange : Color.orange.opacity(0.45))
                        .cornerRadius(4)
                }
                RuleMark(y: .value("Objectif", goal))
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .annotation(position: .top, alignment: .leading) {
                        Text("Objectif \(goal)").font(.caption2).foregroundStyle(.secondary)
                    }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 2)) { _ in
                    AxisValueLabel(format: .dateTime.day().month(.narrow))
                }
            }
        case .weeks:
            let weeks = PushUpStats.lastWeeks(12, totals: totals, today: Date(), calendar: calendar)
            Chart(weeks) { week in
                BarMark(x: .value("Semaine", week.day, unit: .weekOfYear), y: .value("Pompes", week.total))
                    .foregroundStyle(Color.orange)
                    .cornerRadius(4)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .weekOfYear, count: 2)) { _ in
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                }
            }
        }
    }

    // MARK: - Records

    private var recordsGrid: some View {
        let records = PushUpStats.records(entries, totals: totals)
        let streak = PushUpStats.streak(totals: totals, goal: goal, today: Date(), calendar: calendar)
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            RecordTile(value: "\(records.totalPushUps)", label: "pompes au total", icon: "sum")
            RecordTile(value: "\(records.bestSession)", label: "meilleure séance", icon: "trophy.fill")
            RecordTile(value: "\(records.bestDay?.total ?? 0)", label: "meilleur jour", icon: "calendar")
            RecordTile(value: "\(streak.best)", label: "plus longue série (jours)", icon: "flame.fill")
            RecordTile(value: "\(records.sessionCount)", label: "séances", icon: "list.number")
            RecordTile(value: "\(records.activeDays)", label: "jours actifs", icon: "checkmark.circle.fill")
        }
        .padding(.vertical, 4)
    }

    private func delete(_ items: [WorkoutSession]) {
        for item in items { context.delete(item) }
        try? context.save()
    }
}

private struct RecordTile: View {
    let value: String
    let label: String
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon)
                .foregroundStyle(.orange)
            Text(value)
                .font(.title2.bold())
                .monospacedDigit()
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}
