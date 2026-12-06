import PushUpCore
import SwiftData
import SwiftUI

/// Résumé affiché à la fin d'une séance.
struct SessionSummary: Identifiable {
    let id = UUID()
    let count: Int
    let todayTotal: Int
    let goal: Int
    let goalJustReached: Bool
    let streak: Int
    var reps: [RepSample] = []
    var newBadges: [Badge] = []
}

/// Onglet « Aujourd'hui » (§4.1) : objectif du jour, série, semaine, lancement d'une séance.
struct TodayView: View {
    /// Ouvre l'onglet Programme.
    var openProgram: () -> Void = {}
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \WorkoutSession.startedAt, order: .reverse) private var sessions: [WorkoutSession]
    @AppStorage(SettingsKey.dailyGoal) private var goal = Defaults.dailyGoal
    @Environment(ProgramStore.self) private var program
    @AppStorage(SettingsKey.detectionMode) private var detectionMode = DetectionMode.body.rawValue

    @State private var showWorkout = false
    @State private var showManualEntry = false
    @State private var summary: SessionSummary?
    /// Résumé à afficher une fois l'écran de séance fermé (on ne peut pas présenter pendant la fermeture).
    @State private var pendingSummary: SessionSummary?
    @State private var now = Date()

    private var calendar: Calendar { .app }
    private var totals: [Date: Int] { PushUpStats.dailyTotals(sessions.map(\.statEntry), calendar: calendar) }
    private var todayTotal: Int { PushUpStats.total(on: now, totals, calendar: calendar) }
    private var streak: StreakInfo { PushUpStats.streak(totals: totals, goal: goal, today: now, calendar: calendar) }
    private var todaySessions: [WorkoutSession] {
        sessions.filter { calendar.isDate($0.startedAt, inSameDayAs: now) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    goalCard
                    programCard
                    streakCard
                    weekCard
                    startButton
                    if !todaySessions.isEmpty { todayList }
                }
                .padding()
            }
            .navigationTitle("Aujourd'hui")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showManualEntry = true
                    } label: {
                        Label("Ajouter manuellement", systemImage: "plus")
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $showWorkout, onDismiss: {
            summary = pendingSummary
            pendingSummary = nil
        }) {
            WorkoutSessionView(mode: DetectionMode(rawValue: detectionMode) ?? .body) { result in
                save(result)
            }
        }
        .sheet(isPresented: $showManualEntry) {
            ManualEntryView()
        }
        .sheet(item: $summary) { summary in
            SessionSummaryView(summary: summary)
                .presentationDetents(summary.reps.count >= SessionAnalysis.minimumReps || !summary.newBadges.isEmpty ? [.medium, .large] : [.medium])
        }
        .onAppear(perform: refresh)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refresh() }
        }
        .onChange(of: todayTotal) { _, _ in refreshReminders() }
    }

    // MARK: - Cartes

    /// Programme en cours : prochaine séance (ou invitation à en créer un).
    private var programCard: some View {
        Button(action: openProgram) {
            HStack(spacing: 16) {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.title)
                    .foregroundStyle(.orange)
                    .frame(width: 44)
                VStack(alignment: .leading, spacing: 2) {
                    if let state = program.state {
                        let plan = ProgramEngine.plannedSession(state)
                        let due = ProgramEngine.isSessionDue(state, now: now, calendar: calendar)
                        Text(state.completed ? "Programme terminé 🏆" : due ? "Séance du programme aujourd'hui" : "Programme : prochaine séance")
                            .font(.headline)
                        Text(state.completed
                             ? "Objectif \(state.goalReps) atteint"
                             : plan.isTest ? "Test du maximum" : "Niveau \(plan.level) · Jour \(plan.day) · \(plan.sets.map { $0.isMax ? "\($0.target)+" : "\($0.target)" }.joined(separator: "-"))")
                            .font(.subheadline)
                            .foregroundStyle(due ? .orange : .secondary)
                    } else {
                        Text("Programme personnalisé")
                            .font(.headline)
                        Text("Fixez un objectif et progressez à votre niveau")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(.tertiary)
            }
            .padding()
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }

    private var goalCard: some View {
        VStack(spacing: 12) {
            ProgressRing(progress: Double(todayTotal) / Double(max(goal, 1)), lineWidth: 22) {
                VStack(spacing: 2) {
                    Text("\(todayTotal)")
                        .font(.system(size: 56, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("sur \(goal)")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 210, height: 210)
            .animation(.spring, value: todayTotal)

            Text(goalMessage)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 24))
    }

    private var goalMessage: String {
        let remaining = goal - todayTotal
        if remaining <= 0 { return "Objectif du jour atteint 🎉" }
        return "Encore \(remaining) pompe\(remaining > 1 ? "s" : "") pour l'objectif du jour"
    }

    private var streakCard: some View {
        HStack(spacing: 16) {
            Image(systemName: "flame.fill")
                .font(.system(size: 34))
                .foregroundStyle(streak.current > 0 ? .orange : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(streak.current) jour\(streak.current > 1 ? "s" : "") de suite")
                    .font(.title3.bold())
                Text(streakSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if streak.jokers > 0 {
                VStack(spacing: 2) {
                    Text(String(repeating: "🛡️", count: streak.jokers))
                    Text("joker\(streak.jokers > 1 ? "s" : "")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(streak.jokers) joker\(streak.jokers > 1 ? "s" : "") en réserve")
            }
        }
        .padding()
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
    }

    private var streakSubtitle: String {
        if streak.current == 0 { return "Atteignez l'objectif aujourd'hui pour démarrer une série" }
        if !streak.todayDone { return "Atteignez l'objectif aujourd'hui pour la prolonger" }
        return "Record : \(streak.best) jour\(streak.best > 1 ? "s" : "")"
    }

    private var weekCard: some View {
        let week = PushUpStats.currentWeek(totals: totals, today: now, calendar: calendar)
        return HStack {
            ForEach(week) { day in
                let isToday = calendar.isDate(day.day, inSameDayAs: now)
                let isFuture = day.day > now
                VStack(spacing: 6) {
                    Text(day.day.formatted(.dateTime.weekday(.narrow)))
                        .font(.caption.bold())
                        .foregroundStyle(isToday ? .orange : .secondary)
                    ProgressRing(progress: isFuture ? 0 : Double(day.total) / Double(max(goal, 1)), lineWidth: 5) {
                        if day.total >= goal {
                            Image(systemName: "checkmark")
                                .font(.caption.bold())
                                .foregroundStyle(.orange)
                        }
                    }
                    .frame(width: 34, height: 34)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(day.day.formatted(.dateTime.weekday(.wide))) : \(day.total) pompes")
            }
        }
        .padding()
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
    }

    private var startButton: some View {
        VStack(spacing: 10) {
            Picker("Position de l'iPhone", selection: $detectionMode) {
                ForEach(DetectionMode.allCases) { Text($0.label).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            Text((DetectionMode(rawValue: detectionMode) ?? .body).hint)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            startButtonCore
        }
    }

    private var startButtonCore: some View {
        Button {
            showWorkout = true
        } label: {
            Label("Commencer une séance", systemImage: "play.fill")
                .font(.title3.bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .tint(.orange)
    }

    private var todayList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Séances du jour")
                .font(.headline)
            ForEach(todaySessions) { session in
                SessionRow(session: session)
                if session.id != todaySessions.last?.id { Divider() }
            }
        }
        .padding()
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
    }

    // MARK: - Actions

    private func save(_ result: WorkoutResult) {
        let count = result.count
        let startedAt = result.startedAt
        guard count > 0 else { return }
        now = Date()
        var updated = totals
        updated[calendar.startOfDay(for: startedAt), default: 0] += count
        let before = todayTotal
        let after = PushUpStats.total(on: now, updated, calendar: calendar)
        let session = WorkoutSession(
            startedAt: startedAt, duration: result.duration, count: count, source: .camera, reps: result.reps, mode: result.mode
        )
        context.insert(session)
        try? context.save()
        let newBadges = BadgeCenter.consumeNew(BadgeCenter.evaluate(sessions.filter { $0.id != session.id } + [session]))
        pendingSummary = SessionSummary(
            count: count,
            todayTotal: after,
            goal: goal,
            goalJustReached: before < goal && after >= goal,
            streak: PushUpStats.streak(totals: updated, goal: goal, today: now, calendar: calendar).current,
            reps: result.reps,
            newBadges: newBadges
        )
    }

    private func refresh() {
        now = Date()
        BadgeCenter.markExistingAsSeen(sessions)
        refreshReminders()
    }

    private func refreshReminders() {
        ReminderScheduler.refreshAll(todayTotal: todayTotal)
    }
}

/// Ligne d'une séance dans une liste.
struct SessionRow: View {
    let session: WorkoutSession

    var body: some View {
        HStack {
            Image(systemName: session.isManual ? "hand.point.up.left.fill" : "camera.fill")
                .foregroundStyle(.secondary)
                .frame(width: 24)
            VStack(alignment: .leading) {
                Text(session.startedAt.formatted(date: .omitted, time: .shortened))
                if session.duration > 0 {
                    Text(Duration.seconds(session.duration).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text("\(session.count)")
                .font(.title3.bold())
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// Anneau de progression (déborde en un second tour plus clair au-delà de 100 %).
struct ProgressRing<Content: View>: View {
    let progress: Double
    var lineWidth: CGFloat = 16
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack {
            Circle().stroke(Color.orange.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(
                    AngularGradient(colors: [.orange, .pink, .orange], center: .center),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            if progress > 1 {
                Circle()
                    .trim(from: 0, to: min(progress - 1, 1))
                    .stroke(Color.yellow.opacity(0.8), style: StrokeStyle(lineWidth: lineWidth * 0.45, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            content()
        }
    }
}

/// Fin de séance : nombre de pompes, progression du jour, série, badges, analyse.
struct SessionSummaryView: View {
    let summary: SessionSummary
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Text(summary.goalJustReached ? "Objectif atteint ! 🎉" : "Bien joué ! 💪")
                    .font(.title.bold())
                Text("\(summary.count)")
                    .font(.system(size: 72, weight: .heavy, design: .rounded))
                    .foregroundStyle(.orange)
                Text("pompe\(summary.count > 1 ? "s" : "") pendant cette séance")
                    .foregroundStyle(.secondary)
                HStack(spacing: 30) {
                    VStack {
                        Text("\(summary.todayTotal) / \(summary.goal)").font(.headline)
                        Text("aujourd'hui").font(.caption).foregroundStyle(.secondary)
                    }
                    VStack {
                        Text("🔥 \(summary.streak)").font(.headline)
                        Text("jours de suite").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Button("Fermer") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                if !summary.newBadges.isEmpty {
                    NewBadgesView(badges: summary.newBadges)
                }
                if summary.reps.count >= SessionAnalysis.minimumReps {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Analyse de la séance")
                            .font(.title3.bold())
                        SessionAnalysisView(reps: summary.reps)
                    }
                    .padding()
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 18))
                }
            }
            .padding()
        }
    }
}
