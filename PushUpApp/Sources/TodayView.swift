import PushUpCore
import SwiftData
import SwiftUI
import UIKit
import WidgetKit

/// Séance à lancer (programme ou libre).
struct WorkoutLaunch: Identifiable {
    let id = UUID()
    /// nil : séance libre.
    let plan: PlannedSession?
}

/// Onglet « Aujourd'hui » : objectif du jour, la séance à faire (un seul bouton), la semaine.
struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(ProgramStore.self) private var program
    @Query(sort: \WorkoutSession.startedAt, order: .reverse) private var sessions: [WorkoutSession]
    @AppStorage(SettingsKey.dailyGoal) private var goal = Defaults.dailyGoal
    @AppStorage(SettingsKey.miniSets) private var miniSetsEnabled = false

    @State private var launch: WorkoutLaunch?
    @State private var showManualEntry = false
    @State private var showProgramSetup = false
    @State private var sessionEnd: SessionEnd?
    /// Bilan à afficher une fois l'écran de séance fermé (on ne peut pas présenter pendant la fermeture).
    @State private var pendingEnd: SessionEnd?
    @State private var now = Date()
    /// Incrémenté quand l'objectif vient d'être atteint : flamme et étincelles, une fois.
    @State private var celebration = 0
    @State private var showStreakInfo = false

    private var calendar: Calendar { .app }
    private var totals: [Date: Int] { PushUpStats.dailyTotals(sessions.map(\.statEntry), calendar: calendar) }
    private var todayTotal: Int { PushUpStats.total(on: now, totals, calendar: calendar) }
    private var streak: StreakInfo { PushUpStats.streak(totals: totals, goal: goal, today: now, calendar: calendar) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    goalCard
                    sessionCard
                    weekCard
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .toolbar(.hidden, for: .navigationBar)
        }
        .fullScreenCover(item: $launch, onDismiss: {
            sessionEnd = pendingEnd
            pendingEnd = nil
        }) { launch in
            WorkoutFlowView(plan: launch.plan) { result in
                handle(result, plan: launch.plan)
            }
        }
        .sheet(isPresented: $showManualEntry) { ManualEntryView() }
        .sheet(isPresented: $showProgramSetup) { ProgramSetupView(existing: program.state) }
        .sheet(item: $sessionEnd) { end in
            SessionEndView(end: end) { effort in commit(end, effort: effort) }
                .presentationDetents([.large])
        }
        .onAppear(perform: refresh)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refresh() }
        }
        .onChange(of: todayTotal) { _, _ in
            refreshReminders()
            publishWidget()
        }
        .onChange(of: goal) { _, _ in publishWidget() }
        // Programme modifié (objectif, jours…) : les rappels annoncent les bonnes séances.
        .onChange(of: program.state) { _, _ in refreshReminders() }
        // Passage à minuit (ou changement d'heure) avec l'app ouverte : nouvelle journée.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in refresh() }
        .sensoryFeedback(.success, trigger: celebration)
    }

    // MARK: - En-tête

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Eyebrow(text: now.formatted(.dateTime.weekday(.wide).day().month(.wide)), color: .secondary)
                Text("Aujourd'hui")
                    .font(.largeTitle.weight(.heavy))
            }
            Spacer()
            Button {
                showStreakInfo = true
            } label: {
                HStack(spacing: 6) {
                    FlameView(streak: streak.current, height: 18)
                    Text("\(streak.current) jour\(streak.current > 1 ? "s" : "")")
                        .font(.subheadline.bold())
                        .contentTransition(.numericText())
                        .bump(trigger: streak.current, scale: 1.2)
                    if streak.jokers > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "shield.fill")
                            Text("\(streak.jokers)")
                        }
                        .font(.caption.bold())
                        .foregroundStyle(Color.accentOrange)
                    }
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(.secondarySystemGroupedBackground), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Série de \(streak.current) jours, \(streak.jokers) joker\(streak.jokers > 1 ? "s" : "")")
            .accessibilityHint("Explique la série et les jokers")
            .popover(isPresented: $showStreakInfo) {
                StreakInfoView(streak: streak)
                    .presentationCompactAdaptation(.popover)
            }
        }
        .padding(.top, 12)
    }

    // MARK: - Objectif du jour

    private var goalCard: some View {
        HStack(spacing: 20) {
            ProgressRing(progress: Double(todayTotal) / Double(max(goal, 1)), lineWidth: 14) {
                VStack(spacing: 0) {
                    if todayTotal >= goal {
                        FlameView(streak: max(streak.current, 1), height: 26)
                            .popIn(trigger: celebration, delay: 0.1)
                    }
                    Text("\(todayTotal)")
                        .font(.system(size: todayTotal >= goal ? 22 : 30, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("sur \(goal)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .overlay { SparkBurst(trigger: celebration, radius: 72) }
            .frame(width: 112, height: 112)
            .animation(.spring, value: todayTotal)

            VStack(alignment: .leading, spacing: 6) {
                Text(goalTitle)
                    .font(.title3.bold())
                Text(goalSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private var goalTitle: String {
        let remaining = goal - todayTotal
        if remaining <= 0 { return "Objectif atteint !" }
        return "Encore \(remaining) pompe\(remaining > 1 ? "s" : "")"
    }

    private var goalSubtitle: String {
        if todayTotal < goal, let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)),
           streak.jokerDays.contains(yesterday) {
            return "Un joker a protégé votre série hier. À vous de jouer aujourd'hui !"
        }
        if todayTotal >= goal { return streak.current > 1 ? "Série prolongée : \(streak.current) jours." : "Bravo, à demain !" }
        return streak.current > 0 ? "pour l'objectif du jour et garder votre série." : "pour l'objectif du jour."
    }

    // MARK: - La séance à faire

    @ViewBuilder
    private var sessionCard: some View {
        if let state = program.state, !state.completed {
            let plan = ProgramEngine.plannedSession(state)
            if ProgramEngine.isSessionDue(state, now: now, calendar: calendar) {
                programCard(plan, state: state)
            } else {
                if miniSetsEnabled, !ProgramEngine.isFullRestDay(state), !programDoneToday(state) {
                    miniSetCard(state, plan: plan)
                } else {
                    restDayCard(state, plan: plan)
                }
            }
        } else if let state = program.state {
            freeCard(
                eyebrow: "Programme terminé",
                title: "Objectif de \(state.goalReps) d'affilée atteint",
                detail: "Fixez-vous un nouveau défi, ou continuez en séance libre.",
                secondary: ("Nouvel objectif", { showProgramSetup = true })
            )
        } else {
            freeCard(
                eyebrow: "Séance libre",
                title: "Faites vos pompes, l'iPhone compte",
                detail: "Envie d'un plan pour progresser ? Le programme vous propose des séances à votre niveau.",
                secondary: ("Créer un programme", { showProgramSetup = true })
            )
        }
    }

    private func programCard(_ plan: PlannedSession, state: ProgramState) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Eyebrow(text: "Séance du programme")
                Spacer()
                Text(plan.isTest ? (state.afterTaper ? "Test final" : "Test") : plan.shortLabel)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if plan.isTaper {
                Text("Séance légère : \(plan.totalTarget) pompes")
                    .font(.title2.weight(.heavy))
                SetChips(plan: plan)
                Text("L'objectif est à portée. Avant le test final, on allège : \(plan.sets.count) séries faciles, sans aller jusqu'à l'échec, puis 3 jours de repos complet pour arriver frais.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if plan.isTest {
                Text(state.afterTaper ? "Test final : \(state.goalReps) d'affilée" : "Test : le maximum d'affilée")
                    .font(.title2.weight(.heavy))
                Text("Une seule série, le plus de pompes possible sans pause. Le résultat règle votre niveau.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Text("\(plan.totalTarget) pompes en \(plan.sets.count) séries")
                    .font(.title2.weight(.heavy))
                SetChips(plan: plan)
                Text(planExplanation(plan))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            PrimaryButton(title: "Commencer", systemImage: "play.fill") {
                launch = WorkoutLaunch(plan: plan)
            }
            secondaryLinks(("Séance libre", { launch = WorkoutLaunch(plan: nil) }))
        }
        .card()
    }

    private func programDoneToday(_ state: ProgramState) -> Bool {
        state.lastSessionAt.map { calendar.isDate($0, inSameDayAs: now) } ?? false
    }

    private func restDayCard(_ state: ProgramState, plan: PlannedSession) -> some View {
        let next = ProgramEngine.nextSessionDay(state, now: now, calendar: calendar)
        let nextText = next.formatted(.dateTime.weekday(.wide).day())
        let title: String
        let detail: String
        if programDoneToday(state) {
            title = "Séance du programme faite"
            detail = "Prochaine séance : \(nextText). Au moins 48 h entre deux séances : c'est au repos que le muscle se renforce."
        } else if state.afterTaper {
            title = "Repos complet avant le test final"
            detail = "Test final \(nextText). Pas de pompes d'ici là : vous arriverez frais pour viser \(state.goalReps) d'affilée."
        } else {
            title = "Jour de repos pour le programme"
            detail = "Prochaine séance du programme : \(nextText). Vous pouvez quand même faire des pompes pour l'objectif du jour."
        }
        return freeCard(
            eyebrow: "Séance libre",
            title: title,
            detail: detail,
            secondary: ("Avancer la séance du programme", { launch = WorkoutLaunch(plan: plan) })
        )
    }

    private var miniSetsToday: Int {
        sessions.filter { $0.isMiniSet && calendar.isDate($0.startedAt, inSameDayAs: now) }.count
    }

    /// Jour de repos avec mini-séries : 2 séries faciles, espacées dans la journée.
    private func miniSetCard(_ state: ProgramState, plan: PlannedSession) -> some View {
        let mini = ProgramEngine.miniSet(state)
        let target = mini.sets.first?.target ?? 1
        let done = miniSetsToday
        let total = ProgramEngine.miniSetsPerDay
        let next = ProgramEngine.nextSessionDay(state, now: now, calendar: calendar)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Eyebrow(text: "Jour de repos · mini-séries")
                Spacer()
                Text("\(min(done, total)) / \(total) faites")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if done >= total {
                Text("Mini-séries faites")
                    .font(.title2.weight(.heavy))
                Text("C'est tout pour aujourd'hui : récupérez pour la séance de \(next.formatted(.dateTime.weekday(.wide))).")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                PrimaryButton(title: "Séance libre", systemImage: "play.fill") {
                    launch = WorkoutLaunch(plan: nil)
                }
            } else {
                Text("Mini-série : \(target) pompe\(target > 1 ? "s" : "")")
                    .font(.title2.weight(.heavy))
                SegmentBar(count: total, filled: done, height: 6, filledColor: .ringOrange, emptyColor: Color(.systemFill))
                Text("Facile, sans forcer, \(total) fois aujourd'hui à quelques heures d'écart. Ça entretient le geste sans vous fatiguer pour la séance de \(next.formatted(.dateTime.weekday(.wide))).")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                PrimaryButton(title: "Commencer", systemImage: "play.fill") {
                    launch = WorkoutLaunch(plan: mini)
                }
            }
            secondaryLinks(("Avancer la séance du programme", { launch = WorkoutLaunch(plan: plan) }))
        }
        .card()
    }

    private func freeCard(eyebrow: String, title: String, detail: String, secondary: (String, () -> Void)) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Eyebrow(text: eyebrow)
            Text(title)
                .font(.title2.weight(.heavy))
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            PrimaryButton(title: "Commencer", systemImage: "play.fill") {
                launch = WorkoutLaunch(plan: nil)
            }
            secondaryLinks(secondary)
        }
        .card()
    }

    private func secondaryLinks(_ first: (String, () -> Void)) -> some View {
        ViewThatFits {
            HStack(spacing: 24) {
                Button(first.0, action: first.1)
                Button("Ajouter à la main") { showManualEntry = true }
            }
            VStack(spacing: 8) {
                Button(first.0, action: first.1)
                Button("Ajouter à la main") { showManualEntry = true }
            }
        }
        .font(.subheadline.weight(.semibold))
        .tint(Color.accentOrange)
        .frame(maxWidth: .infinity)
    }

    private func planExplanation(_ plan: PlannedSession) -> String {
        if plan.isTaper { return "Le chiffre = pompes à faire dans la série, sans forcer. \(restText(plan.restSeconds)) de repos entre chaque." }
        var text = "Le chiffre = pompes à faire dans la série."
        if let last = plan.sets.last, last.isMax {
            text += " Dernière série : au moins \(last.target), puis le plus possible."
        }
        return text + " \(restText(plan.restSeconds)) de repos entre chaque."
    }

    // MARK: - Semaine

    private var weekCard: some View {
        let week = PushUpStats.currentWeek(totals: totals, today: now, calendar: calendar)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Cette semaine")
                .font(.headline)
            HStack(spacing: 6) {
                ForEach(week) { day in
                    let isToday = calendar.isDate(day.day, inSameDayAs: now)
                    let done = day.total >= goal
                    let joker = streak.jokerDays.contains(calendar.startOfDay(for: day.day))
                    VStack(spacing: 6) {
                        Text(day.day.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption.bold())
                            .foregroundStyle(isToday ? Color.accentOrange : .secondary)
                        RoundedRectangle(cornerRadius: 8)
                            .fill(done ? Color.ringOrange : day.total > 0 ? Color.ringOrange.opacity(0.35) : Color(.systemFill))
                            .overlay {
                                if done { FlameGlyph(color: .white, height: 13) }
                                if joker {
                                    Image(systemName: "shield.fill")
                                        .font(.caption)
                                        .foregroundStyle(Color.accentOrange)
                                }
                                if isToday && !done {
                                    RoundedRectangle(cornerRadius: 8)
                                        .strokeBorder(Color.ringOrange, style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                                }
                            }
                            .frame(height: 28)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(day.day.formatted(.dateTime.weekday(.wide))) : \(day.total) pompes\(done ? ", objectif atteint" : joker ? ", protégé par un joker" : "")")
                }
            }
        }
        .card(padding: 16)
    }

    // MARK: - Fin de séance

    private func handle(_ result: WorkoutResult, plan: PlannedSession?) {
        guard result.count > 0 else { return }
        now = Date()
        var updated = totals
        updated[calendar.startOfDay(for: result.startedAt), default: 0] += result.count
        let before = todayTotal
        let after = PushUpStats.total(on: now, updated, calendar: calendar)
        let isMini = plan?.isMini ?? false
        let programPlan = isMini ? nil : plan
        let session = WorkoutSession(
            startedAt: result.startedAt, duration: result.duration, count: result.count, source: .camera,
            isTest: programPlan?.isTest ?? false,
            programLevel: programPlan.flatMap { $0.isTest ? nil : $0.level },
            programDay: programPlan.flatMap { $0.isTest ? nil : $0.day },
            setReps: result.setReps, reps: result.reps, mode: result.mode, isMiniSet: isMini
        )
        context.insert(session)
        try? context.save()
        let badges = BadgeCenter.consumeNew(BadgeCenter.evaluate(sessions.filter { $0.id != session.id } + [session]))
        pendingEnd = SessionEnd(
            result: result,
            plan: programPlan,
            programBefore: programPlan == nil ? nil : program.state,
            todayTotal: after,
            goal: goal,
            goalJustReached: before < goal && after >= goal,
            streak: PushUpStats.streak(totals: updated, goal: goal, today: now, calendar: calendar).current,
            newBadges: badges
        )
    }

    /// À la fermeture du bilan : le programme avance selon le résultat et le ressenti.
    private func commit(_ end: SessionEnd, effort: Effort?) {
        if end.goalJustReached {
            // Une fois le bilan fermé : la flamme sort de l'anneau.
            Task {
                try? await Task.sleep(for: .milliseconds(450))
                celebration += 1
            }
        }
        if let plan = end.plan {
            let outcome = program.record(setReps: end.programSetReps, effort: plan.isTest ? nil : effort)
            if case .completed? = outcome { BadgeCenter.recordProgramCompletion() }
        }
        refreshReminders()
    }

    private func refresh() {
        now = Date()
        program.checkInactivity()
        BadgeCenter.markExistingAsSeen(sessions)
        refreshReminders()
        publishWidget()
    }

    /// Met à jour le widget « Aujourd'hui » (s'il y a quelque chose de nouveau).
    private func publishWidget() {
        let snapshot = WidgetSnapshot(
            day: calendar.startOfDay(for: now), todayTotal: todayTotal, goal: goal,
            streak: streak.current, jokers: streak.jokers
        )
        if snapshot.save() { WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.kind) }
    }

    private func refreshReminders() {
        ReminderScheduler.refreshAll(todayTotal: todayTotal)
    }
}

/// Les séries d'une séance : le nombre de pompes, et « série n » ou « max » dessous.
struct SetChips: View {
    let plan: PlannedSession

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(plan.sets.enumerated()), id: \.offset) { index, set in
                VStack(spacing: 0) {
                    Text(set.isMax ? "\(set.target)+" : "\(set.target)")
                        .font(.title3.bold())
                        .monospacedDigit()
                    Text(set.isMax ? "max" : "série \(index + 1)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(set.isMax ? Color.softOrangeStrong : Color.softOrange, in: RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(.black)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(set.isMax ? "Dernière série : au moins \(set.target), puis le maximum" : "Série \(index + 1) : \(set.target) pompes")
            }
        }
    }
}


struct SessionRow: View {
    let session: WorkoutSession

    private var kind: String {
        if let program = session.programLabel { return program == "Test" ? "test du programme" : "programme · \(program.lowercased())" }
        if session.isMiniSet { return "mini-série" }
        return session.isManual ? "ajout à la main" : "séance libre"
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.startedAt.formatted(date: .omitted, time: .shortened))
                Text(kind)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(session.count)")
                .font(.title3.bold())
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// Explication de la série et des jokers (popover de la pastille).
struct StreakInfoView: View {
    let streak: StreakInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                FlameView(streak: streak.current, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(streak.current) jour\(streak.current > 1 ? "s" : "") de suite")
                        .font(.headline)
                    Text("Record : \(streak.best) jour\(streak.best > 1 ? "s" : "")")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 10) {
                Image(systemName: "shield.fill")
                    .font(.title2)
                    .foregroundStyle(Color.accentOrange)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(streak.jokers) joker\(streak.jokers > 1 ? "s" : "") sur \(PushUpStats.maxJokers)")
                        .font(.headline)
                    Text("Vous gagnez un joker tous les \(PushUpStats.jokerEvery) jours d'objectif atteint. Un jour manqué en utilise un tout seul : la série continue.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(18)
        .frame(width: 320)
    }
}
