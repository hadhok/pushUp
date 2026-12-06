import PushUpCore
import SwiftData
import SwiftUI

/// Défis du moment (carte compacte, onglet Progrès).
struct ChallengesSection: View {
    let challenges: [Challenge]

    var body: some View {
        ForEach(challenges) { challenge in
            ChallengeRow(challenge: challenge)
        }
    }
}

struct ChallengeRow: View {
    let challenge: Challenge
    var showsPeriod = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: challenge.isCompleted ? "checkmark.seal.fill" : challenge.symbol)
                .font(.title2)
                .foregroundStyle(challenge.isCompleted ? .green : .orange)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(showsPeriod ? challenge.period.start.formatted(.dateTime.month(.wide).year()) : challenge.title)
                        .font(.headline)
                    Spacer()
                    Text("\(challenge.value) / \(challenge.target)")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Text(challenge.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ProgressView(value: challenge.progress)
                    .tint(challenge.isCompleted ? .green : .orange)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// Tous les badges, par catégorie, et l'historique des défis du mois.
struct BadgesView: View {
    @Query private var sessions: [WorkoutSession]
    @AppStorage(SettingsKey.dailyGoal) private var goal = Defaults.dailyGoal
    @State private var selected: BadgeStatus?

    private var statuses: [BadgeStatus] { BadgeCenter.evaluate(sessions) }

    var body: some View {
        let statuses = statuses
        let records = sessions.map(\.badgeRecord)
        List {
            Section {
                let unlocked = statuses.filter(\.isUnlocked).count
                HStack {
                    Text("\(unlocked) badge\(unlocked > 1 ? "s" : "") sur \(statuses.count)")
                        .font(.headline)
                    Spacer()
                    ProgressView(value: Double(unlocked) / Double(max(statuses.count, 1)))
                        .tint(.orange)
                        .frame(width: 120)
                }
            }

            Section("Défis du moment") {
                ChallengesSection(challenges: ChallengeEngine.current(records, goal: goal, today: Date(), calendar: .app))
            }

            ForEach(Badge.Category.allCases, id: \.self) { category in
                let items = statuses.filter { $0.badge.category == category }
                if !items.isEmpty {
                    Section(category.title) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 12)], spacing: 16) {
                            ForEach(items) { status in
                                Button {
                                    selected = status
                                } label: {
                                    BadgeCell(status: status)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }
            }

            let past = ChallengeEngine.pastMonths(records, goal: goal, today: Date(), calendar: .app)
            if !past.isEmpty {
                Section("Défis des mois précédents") {
                    ForEach(past) { ChallengeRow(challenge: $0, showsPeriod: true) }
                }
            }
        }
        .navigationTitle("Défis et badges")
        .sheet(item: $selected) { status in
            BadgeDetailSheet(status: status)
                .presentationDetents([.fraction(0.4)])
        }
    }
}

private struct BadgeCell: View {
    let status: BadgeStatus

    var body: some View {
        VStack(spacing: 6) {
            BadgeMedal(badge: status.badge, unlocked: status.isUnlocked)
            Text(status.badge.title)
                .font(.caption.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if status.isUnlocked {
                Text(status.unlockedAt?.formatted(.dateTime.day().month(.abbreviated)) ?? "")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                ProgressView(value: status.progress)
                    .tint(.orange)
                    .frame(width: 60)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct BadgeDetailSheet: View {
    let status: BadgeStatus

    var body: some View {
        VStack(spacing: 12) {
            BadgeMedal(badge: status.badge, unlocked: status.isUnlocked, size: 84)
            Text(status.badge.title)
                .font(.title2.bold())
            Text(status.badge.detail)
                .foregroundStyle(.secondary)
            if let date = status.unlockedAt {
                Text("Débloqué le \(date.formatted(date: .long, time: .omitted))")
                    .font(.subheadline)
            } else if status.badge.target > 1 {
                ProgressView(value: status.progress) {
                    Text("\(status.value) / \(status.badge.target)")
                        .font(.subheadline.monospacedDigit())
                }
                .tint(.orange)
                .padding(.horizontal, 40)
            } else {
                Text("Pas encore débloqué")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
    }
}
