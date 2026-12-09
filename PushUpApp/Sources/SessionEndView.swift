import PushUpCore
import SwiftUI

/// Tout ce qu'il faut pour le bilan d'une séance.
struct SessionEnd: Identifiable {
    let id = UUID()
    let result: WorkoutResult
    /// Séance du programme, sinon nil.
    let plan: PlannedSession?
    /// État du programme avant la séance (pour annoncer la suite selon le ressenti).
    let programBefore: ProgramState?
    let todayTotal: Int
    let goal: Int
    let goalJustReached: Bool
    let streak: Int
    let newBadges: [Badge]

    var programSetReps: [Int] { result.setReps.isEmpty ? [result.count] : result.setReps }
}

/// Bilan sur un seul écran : le total, ce que ça change, le ressenti, le badge, l'analyse (repliée).
struct SessionEndView: View {
    let end: SessionEnd
    /// Appelé une seule fois à la fermeture, avec le ressenti (séance du programme hors test).
    let onClose: (Effort?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var effort: Effort = .ok
    @State private var showAnalysis = false
    @State private var closed = false
    /// Total affiché, qui compte jusqu'au résultat à l'ouverture.
    @State private var shownCount = 0
    @State private var flameTrigger = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var asksEffort: Bool { end.plan.map { !$0.isTest && !$0.isTaper } ?? false }
    /// Séance du programme (hors mini-série) : on rappelle d'équilibrer avec du tirage.
    private var showsPullTip: Bool { end.plan.map { !$0.isMini } ?? false }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                hero
                statusCard.riseIn(delay: 0.85)
                if asksEffort { effortCard.riseIn(delay: 1.0) }
                if showsPullTip { PullBalanceTip().card(padding: 16, radius: 18).riseIn(delay: 1.1) }
                if let badge = end.newBadges.first { badgeCard(badge).riseIn(delay: 1.15) }
                if end.result.reps.count >= SessionAnalysis.minimumReps { analysisCard.riseIn(delay: 1.3) }
                PrimaryButton(title: "Terminé") { close() }
                    .padding(.top, 6)
                    .riseIn(delay: 1.3)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
        }
        .background(Color(.systemGroupedBackground))
        .onDisappear { close() }
        .task { await countUp() }
        .sensoryFeedback(.success, trigger: flameTrigger)
    }

    /// Le total compte jusqu'au résultat (≈ 0,8 s), puis la flamme sort.
    private func countUp() async {
        let target = end.result.count
        if reduceMotion {
            shownCount = target
        } else {
            while shownCount < target {
                try? await Task.sleep(for: .milliseconds(30))
                let step = max(1, Int((Double(target - shownCount) * 0.16).rounded()))
                withAnimation(.linear(duration: 0.03)) { shownCount = min(target, shownCount + step) }
            }
        }
        try? await Task.sleep(for: .milliseconds(250))
        if end.todayTotal >= end.goal { flameTrigger += 1 }
    }

    private func close() {
        guard !closed else { return }
        closed = true
        onClose(asksEffort ? effort : nil)
        dismiss()
    }

    // MARK: - Total

    private var hero: some View {
        VStack(spacing: 2) {
            Text(end.goalJustReached ? "Objectif atteint !" : "Bravo !")
                .font(.title.weight(.heavy))
            Text("\(shownCount)")
                .font(.system(size: 80, weight: .heavy, design: .rounded))
                .contentTransition(.numericText())
                .foregroundStyle(Color.accentOrange)
                .monospacedDigit()
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private var subtitle: String {
        let word = end.result.count > 1 ? "pompes" : "pompe"
        if end.result.setReps.count > 1 {
            return "\(word) · " + end.result.setReps.map(String.init).joined(separator: " · ")
        }
        if end.plan?.isTest == true { return "\(word) d'affilée" }
        return word
    }

    // MARK: - Ce que ça change

    private var statusCard: some View {
        HStack(alignment: .top, spacing: 12) {
            if end.todayTotal >= end.goal {
                FlameView(streak: max(end.streak, 1), height: 32)
                    .popIn(trigger: flameTrigger)
            } else {
                Image(systemName: "circle.dashed")
                    .font(.title2)
                    .foregroundStyle(Color.accentOrange)
            }
            Text(statusText)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 16, radius: 18)
    }

    private var statusText: AttributedString {
        var parts: [String] = []
        let remaining = end.goal - end.todayTotal
        if remaining <= 0 {
            parts.append(end.streak > 1 ? "Objectif du jour atteint : \(end.streak) jours de suite." : "Objectif du jour atteint.")
        } else {
            parts.append("Encore \(remaining) pour l'objectif du jour (\(end.todayTotal) / \(end.goal)).")
        }
        if let message = programMessage { parts.append("Programme : " + message) }
        return AttributedString(parts.joined(separator: " "))
    }

    /// Ce que le programme va faire, recalculé selon le ressenti choisi.
    private var programMessage: String? {
        guard let state = end.programBefore, end.plan != nil else { return nil }
        let (next, outcome) = ProgramEngine.apply(setReps: end.programSetReps, effort: asksEffort ? effort : nil, to: state, at: Date())
        if case .completed = outcome { return outcome.message }
        let plan = ProgramEngine.plannedSession(next)
        let following = next.afterTaper ? "le test final" : plan.isTest ? "un test du maximum"
            : plan.isTaper ? "une séance légère avant le test final" : "niveau \(plan.level), jour \(plan.day)"
        let day = ProgramEngine.nextSessionDay(next, now: Date(), calendar: .app).formatted(.dateTime.weekday(.wide))
        return "\(outcome.message) Prochaine séance : \(following), \(day)."
    }

    // MARK: - Ressenti

    private var effortCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Comment c'était ?")
                .font(.headline)
            HStack(spacing: 8) {
                ForEach(Effort.allCases, id: \.self) { option in
                    Button {
                        effort = option
                    } label: {
                        Text(option.label)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(effort == option ? Color.softOrange : Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(effort == option ? Color.accentOrange : Color(.separator), lineWidth: 2)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(effort == option ? .isSelected : [])
                }
            }
            Text("Le programme s'adapte à votre réponse.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .card(padding: 16, radius: 18)
    }

    // MARK: - Badge

    private func badgeCard(_ badge: Badge) -> some View {
        HStack(spacing: 14) {
            BadgeMedal(badge: badge, size: 52)
                .popIn(trigger: flameTrigger, delay: 0.3)
            VStack(alignment: .leading, spacing: 2) {
                Eyebrow(text: end.newBadges.count > 1 ? "\(end.newBadges.count) nouveaux badges" : "Nouveau badge")
                Text("\(badge.title) · \(badge.detail)")
                    .font(.headline)
                if end.newBadges.count > 1 {
                    Text(end.newBadges.dropFirst().map(\.title).joined(separator: ", "))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .card(padding: 16, radius: 18)
        .shineOnce(delay: 1.6)
    }

    // MARK: - Analyse

    private var analysisCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation { showAnalysis.toggle() }
            } label: {
                HStack {
                    Text("Analyse de la séance")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(showAnalysis ? "Masquer" : "Voir")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentOrange)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if showAnalysis {
                SessionAnalysisView(reps: end.result.reps, setReps: end.result.setReps)
            }
        }
        .card(padding: 16, radius: 18)
    }
}
