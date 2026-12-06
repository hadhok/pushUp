import PushUpCore
import SwiftData
import SwiftUI

/// Séance du programme à lancer.
struct ProgramLaunch: Identifiable {
    let id = UUID()
    let plan: PlannedSession
}

/// Onglet « Programme » (§4.6, §6) : objectif, niveau, prochaine séance, progression.
struct ProgramScreen: View {
    @Environment(ProgramStore.self) private var program
    @Environment(\.modelContext) private var context
    @AppStorage(SettingsKey.detectionMode) private var detectionMode = DetectionMode.body.rawValue

    @State private var showSetup = false
    @State private var launch: ProgramLaunch?
    @State private var pendingResult: (plan: PlannedSession, result: WorkoutResult)?
    @State private var effortRequest: EffortRequest?
    @State private var programResult: ProgramResult?
    @Query private var sessions: [WorkoutSession]
    @State private var confirmStop = false

    private var mode: DetectionMode { DetectionMode(rawValue: detectionMode) ?? .body }

    var body: some View {
        NavigationStack {
            Group {
                if let state = program.state {
                    overview(state)
                } else {
                    intro
                }
            }
            .navigationTitle("Programme")
        }
        .sheet(isPresented: $showSetup) {
            ProgramSetupView(existing: program.state)
        }
        .fullScreenCover(item: $launch, onDismiss: handleSessionEnd) { launch in
            WorkoutSessionView(mode: mode, plan: launch.plan) { result in
                pendingResult = (launch.plan, result)
            }
        }
        .sheet(item: $effortRequest) { request in
            EffortSheet(setReps: request.result.setReps) { effort in
                effortRequest = nil
                record(plan: request.plan, result: request.result, effort: effort)
            }
            .presentationDetents([.medium])
            .interactiveDismissDisabled()
        }
        .sheet(item: $programResult) { result in
            ProgramResultView(result: result)
                .presentationDetents([.medium, .large])
        }
        .confirmationDialog("Arrêter le programme ?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Arrêter", role: .destructive) { program.stop() }
        } message: {
            Text("Votre progression dans le programme sera perdue. L'historique des séances est conservé.")
        }
        .onAppear { program.checkInactivity() }
    }

    // MARK: - Pas de programme

    private var intro: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 64))
                    .foregroundStyle(.orange)
                    .padding(.top, 30)
                Text("Un programme fait pour vous")
                    .font(.title.bold())
                    .multilineTextAlignment(.center)
                VStack(alignment: .leading, spacing: 12) {
                    Label("Fixez votre objectif : 20, 50, 100 pompes d'affilée…", systemImage: "target")
                    Label("Un test donne votre niveau de départ (1 à 10)", systemImage: "gauge.with.dots.needle.33percent")
                    Label("Séances guidées : 5 séries, repos chronométrés, coach vocal", systemImage: "figure.strengthtraining.functional")
                    Label("Le programme s'adapte à vos résultats et à votre ressenti", systemImage: "arrow.triangle.branch")
                }
                .font(.body)
                Button {
                    showSetup = true
                } label: {
                    Text("Créer mon programme")
                        .font(.title3.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
            }
            .padding()
        }
    }

    // MARK: - Programme en cours

    private func overview(_ state: ProgramState) -> some View {
        let plan = ProgramEngine.plannedSession(state)
        return List {
            Section {
                goalHeader(state)
            }

            Section("Prochaine séance") {
                if state.completed {
                    completedView(state)
                } else {
                    nextSession(state, plan: plan)
                }
            }

            if !state.completed {
                Section("Niveaux") {
                    LevelMap(current: state.level, day: state.day)
                }
            }

            Section {
                Button("Faire un test maintenant") {
                    program.scheduleTest()
                }
                .disabled(state.nextIsTest || state.completed)
                Button("Modifier l'objectif ou les jours") { showSetup = true }
                Button("Arrêter le programme", role: .destructive) { confirmStop = true }
            }
        }
    }

    private func goalHeader(_ state: ProgramState) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading) {
                    Text("Objectif")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(state.goalReps) pompes d'affilée")
                        .font(.title2.bold())
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Text("Niveau")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(state.level) / \(ProgramEngine.levelCount)")
                        .font(.title2.bold())
                        .monospacedDigit()
                }
            }
            ProgressView(value: min(1, Double(state.bestSet) / Double(max(state.goalReps, 1)))) {
                Text("Meilleure série : \(state.bestSet)")
                    .font(.subheadline)
            }
            .tint(.orange)
            Text("Jours d'entraînement : \(WeekdayFormatting.describe(state.trainingWeekdays))")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func nextSession(_ state: ProgramState, plan: PlannedSession) -> some View {
        let calendar = Calendar.app
        let due = ProgramEngine.isSessionDue(state, now: Date(), calendar: calendar)
        let nextDay = ProgramEngine.nextTrainingDay(from: Date(), weekdays: state.trainingWeekdays, calendar: calendar)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(plan.isTest ? "Test du maximum" : "Niveau \(plan.level) · Jour \(plan.day)")
                    .font(.headline)
                Spacer()
                Text(due ? "Aujourd'hui" : nextDay.formatted(.dateTime.weekday(.wide).day()))
                    .font(.subheadline)
                    .foregroundStyle(due ? .orange : .secondary)
            }
            if plan.isTest {
                Text("Une seule série : faites le plus de pompes possible, sans pause. Le résultat règle votre niveau.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 8) {
                    ForEach(Array(plan.sets.enumerated()), id: \.offset) { _, set in
                        Text(set.isMax ? "\(set.target)+" : "\(set.target)")
                            .font(.headline.monospacedDigit())
                            .frame(minWidth: 40, minHeight: 34)
                            .background(Color.orange.opacity(set.isMax ? 0.35 : 0.18), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                Text("Repos de \(plan.restSeconds) s entre les séries · \(plan.totalTarget) pompes au minimum")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Text("Mode : \(mode.label) (à changer dans l'onglet Aujourd'hui)")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button {
                launch = ProgramLaunch(plan: plan)
            } label: {
                Label(plan.isTest ? "Commencer le test" : "Commencer la séance", systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
        }
        .padding(.vertical, 4)
    }

    private func completedView(_ state: ProgramState) -> some View {
        VStack(spacing: 12) {
            Text("🏆")
                .font(.system(size: 60))
            Text("Objectif atteint : \(state.bestSet) pompes d'affilée !")
                .font(.headline)
                .multilineTextAlignment(.center)
            Button("Nouvel objectif") { showSetup = true }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical)
    }

    // MARK: - Fin de séance

    private func handleSessionEnd() {
        guard let pending = pendingResult else { return }
        pendingResult = nil
        guard pending.result.count > 0 else { return }
        if pending.plan.isTest {
            record(plan: pending.plan, result: pending.result, effort: nil)
        } else {
            effortRequest = EffortRequest(plan: pending.plan, result: pending.result)
        }
    }

    private func record(plan: PlannedSession, result: WorkoutResult, effort: Effort?) {
        let session = WorkoutSession(
            startedAt: result.startedAt, duration: result.duration, count: result.count, source: .camera,
            isTest: plan.isTest, programLevel: plan.isTest ? nil : plan.level, programDay: plan.isTest ? nil : plan.day,
            setReps: result.setReps, reps: result.reps, mode: result.mode
        )
        context.insert(session)
        try? context.save()
        let setReps = result.setReps.isEmpty ? [result.count] : result.setReps
        let outcome = program.record(setReps: setReps, effort: effort)
        if case .completed? = outcome { BadgeCenter.recordProgramCompletion() }
        let badges = BadgeCenter.consumeNew(BadgeCenter.evaluate(sessions.filter { $0.id != session.id } + [session]))
        programResult = ProgramResult(
            message: outcome?.message ?? "Séance enregistrée.", setReps: setReps, reps: result.reps, newBadges: badges
        )
    }
}

struct ProgramResult: Identifiable {
    let id = UUID()
    let message: String
    let setReps: [Int]
    let reps: [RepSample]
    let newBadges: [Badge]
}

/// Bilan d'une séance du programme : décision du programme, séries, badges, analyse.
private struct ProgramResultView: View {
    let result: ProgramResult
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text("Séance terminée 💪")
                    .font(.title.bold())
                Text(result.setReps.map(String.init).joined(separator: " · "))
                    .font(.title2.monospacedDigit().bold())
                    .foregroundStyle(.orange)
                Text(result.message)
                    .multilineTextAlignment(.center)
                Button("Fermer") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                if !result.newBadges.isEmpty {
                    NewBadgesView(badges: result.newBadges)
                }
                if result.reps.count >= SessionAnalysis.minimumReps {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Analyse de la séance")
                            .font(.title3.bold())
                        SessionAnalysisView(reps: result.reps)
                    }
                    .padding()
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 18))
                }
            }
            .padding()
        }
    }
}

struct EffortRequest: Identifiable {
    let id = UUID()
    let plan: PlannedSession
    let result: WorkoutResult
}

/// « Comment c'était ? » : le ressenti sert à ajuster le programme.
private struct EffortSheet: View {
    let setReps: [Int]
    let onSelect: (Effort) -> Void

    var body: some View {
        VStack(spacing: 18) {
            Text("Comment c'était ?")
                .font(.title2.bold())
            Text("Séries : \(setReps.map(String.init).joined(separator: " · ")) — total \(setReps.reduce(0, +))")
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                ForEach(Effort.allCases, id: \.self) { effort in
                    Button {
                        onSelect(effort)
                    } label: {
                        VStack(spacing: 6) {
                            Text(effort == .easy ? "😌" : effort == .ok ? "💪" : "🥵")
                                .font(.largeTitle)
                            Text(effort.label)
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding()
    }
}

/// Carte des 10 niveaux, avec le niveau et le jour en cours.
private struct LevelMap: View {
    let current: Int
    let day: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(1...ProgramEngine.levelCount, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(level < current ? Color.orange : level == current ? Color.orange.opacity(0.55) : Color.secondary.opacity(0.2))
                        .frame(height: 26)
                        .overlay(Text("\(level)").font(.caption2.bold()).foregroundStyle(level <= current ? .white : .secondary))
                }
            }
            let plan = ProgramEngine.session(level: current, day: day)
            Text("Série max du niveau \(current) : de \(ProgramEngine.session(level: current, day: 1).sets.last?.target ?? 0) à \(ProgramEngine.session(level: current, day: 3).sets.last?.target ?? 0) pompes · jour \(plan.day) / 3")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

/// Création ou modification du programme.
struct ProgramSetupView: View {
    let existing: ProgramState?

    @Environment(ProgramStore.self) private var program
    @Environment(\.dismiss) private var dismiss
    @State private var goal = 50
    @State private var weekdays: [Int] = [2, 4, 6]
    @State private var knowsMax = false
    @State private var currentMax = 10

    private let presets = [20, 30, 50, 75, 100, 150]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Objectif", selection: $goal) {
                        ForEach(presets, id: \.self) { Text("\($0)").tag($0) }
                        if !presets.contains(goal) { Text("\(goal)").tag(goal) }
                    }
                    .pickerStyle(.segmented)
                    Stepper("Objectif : \(goal) pompes d'affilée", value: $goal, in: 10...300, step: 5)
                } header: {
                    Text("Objectif")
                } footer: {
                    Text("Le nombre de pompes que vous voulez réussir en une seule série.")
                }

                Section {
                    WeekdayPicker(selection: $weekdays)
                } header: {
                    Text("Jours d'entraînement")
                } footer: {
                    Text("3 séances par semaine conseillées, avec un jour de repos entre deux séances.")
                }

                if existing == nil {
                    Section {
                        Picker("Niveau de départ", selection: $knowsMax) {
                            Text("Faire le test").tag(false)
                            Text("Je connais mon max").tag(true)
                        }
                        .pickerStyle(.segmented)
                        if knowsMax {
                            Stepper("Mon maximum : \(currentMax) pompes", value: $currentMax, in: 0...200)
                        }
                    } header: {
                        Text("Niveau de départ")
                    } footer: {
                        Text(knowsMax
                             ? "Niveau de départ : \(ProgramEngine.startingLevel(forMax: currentMax)) / 10."
                             : "La première séance sera un test : une série, le plus de pompes possible.")
                    }
                }

                if existing == nil && knowsMax && currentMax >= goal {
                    Section {
                        Text("Vous faites déjà \(currentMax) pompes : choisissez un objectif plus élevé.")
                            .foregroundStyle(.orange)
                    }
                }
            }
            .navigationTitle(existing == nil ? "Nouveau programme" : "Modifier le programme")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existing == nil ? "Créer" : "Enregistrer") { save() }
                        .disabled(weekdays.isEmpty || (existing == nil && knowsMax && currentMax >= goal))
                }
            }
            .onAppear {
                if let existing {
                    goal = existing.completed ? max(existing.goalReps + 10, existing.bestSet + 10) : existing.goalReps
                    weekdays = existing.trainingWeekdays
                }
            }
        }
    }

    private func save() {
        if let existing, !existing.completed {
            program.update(goalReps: goal, trainingWeekdays: weekdays)
        } else if let existing {
            // Programme terminé : on repart avec le nouvel objectif, au niveau de la meilleure série.
            program.start(goalReps: goal, trainingWeekdays: weekdays, testMax: existing.bestSet)
        } else {
            program.start(goalReps: goal, trainingWeekdays: weekdays, testMax: knowsMax ? currentMax : nil)
        }
        dismiss()
    }
}

/// Choix des jours de la semaine (Calendar.weekday).
struct WeekdayPicker: View {
    @Binding var selection: [Int]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(WeekdayFormatting.orderedWeekdays, id: \.self) { day in
                let selected = selection.contains(day)
                Button {
                    if selected { selection.removeAll { $0 == day } } else { selection.append(day) }
                } label: {
                    Text(Calendar.app.veryShortWeekdaySymbols[day - 1])
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(selected ? Color.orange : Color.secondary.opacity(0.15), in: Circle())
                        .foregroundStyle(selected ? .white : .primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Calendar.app.weekdaySymbols[day - 1])
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}
