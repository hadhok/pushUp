import PushUpCore
import SwiftData
import SwiftUI

/// Page « Programme » (ouverte depuis Profil) : objectif, niveau, modifications.
/// Les séances se lancent depuis l'onglet Aujourd'hui.
struct ProgramView: View {
    @Environment(ProgramStore.self) private var program
    @State private var showSetup = false
    @State private var confirmStop = false
    @AppStorage(SettingsKey.miniSets) private var miniSetsEnabled = false

    var body: some View {
        Group {
            if let state = program.state {
                overview(state)
            } else {
                intro
            }
        }
        .navigationTitle("Programme")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showSetup) {
            ProgramSetupView(existing: program.state)
        }
        .confirmationDialog("Arrêter le programme ?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Arrêter", role: .destructive) { program.stop() }
        } message: {
            Text("Votre progression dans le programme sera perdue. L'historique des séances est conservé.")
        }
        .onAppear { program.checkInactivity() }
    }

    private var intro: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 56))
                    .foregroundStyle(Color.accentOrange)
                    .padding(.top, 30)
                Text("Un programme à votre niveau")
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                VStack(alignment: .leading, spacing: 12) {
                    Label("Choisissez un objectif : 20, 50, 100 pompes d'affilée…", systemImage: "target")
                    Label("Des séances de 5 séries, 3 fois par semaine", systemImage: "calendar")
                    Label("Des séries calculées sur votre maximum, qui montent avec vous", systemImage: "arrow.triangle.branch")
                }
                PrimaryButton(title: "Créer mon programme") { showSetup = true }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
    }

    private func overview(_ state: ProgramState) -> some View {
        let plan = ProgramEngine.plannedSession(state)
        let nextDay = ProgramEngine.nextSessionDay(state, now: Date(), calendar: .app)
        let due = ProgramEngine.isSessionDue(state, now: Date(), calendar: .app)
        return List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading) {
                            Text("Objectif").font(.caption).foregroundStyle(.secondary)
                            Text("\(state.goalReps) d'affilée").font(.title2.bold())
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text("Max estimé").font(.caption).foregroundStyle(.secondary)
                            Text("\(state.estimatedMax)").font(.title2.bold()).monospacedDigit()
                        }
                    }
                    ProgressView(value: min(1, Double(state.bestSet) / Double(max(state.goalReps, 1)))) {
                        Text("Meilleure série : \(state.bestSet) pompes").font(.subheadline)
                    }
                    .tint(Color.accentOrange)
                }
                .padding(.vertical, 4)
            }

            if state.completed {
                Section {
                    Label("Objectif atteint : \(state.bestSet) pompes d'affilée !", systemImage: "trophy.fill")
                        .foregroundStyle(Color.accentOrange)
                    Button("Choisir un nouvel objectif") { showSetup = true }
                }
            } else {
                Section {
                    LabeledContent("Prochaine séance", value: due ? "Aujourd'hui" : nextDay.formatted(.dateTime.weekday(.wide).day()))
                    LabeledContent("Au programme", value: state.afterTaper ? "Test final" : plan.isTest ? "Test du maximum"
                        : plan.isTaper ? "Séance légère · \(plan.setsText)" : plan.setsText)
                    LabeledContent("Jours", value: WeekdayFormatting.describe(state.trainingWeekdays))
                    NavigationLink {
                        ProgramPlanView()
                    } label: {
                        Label("Voir tout le programme", systemImage: "calendar")
                            .foregroundStyle(Color.accentOrange)
                    }
                } footer: {
                    Text("La séance se lance depuis l'onglet Aujourd'hui.")
                }
                Section {
                    Toggle("Mini-séries les jours de repos", isOn: $miniSetsEnabled)
                        .tint(Color.accentOrange)
                } footer: {
                    Text("Facultatif. 2 séries faciles (\(ProgramEngine.miniSet(state).sets.first?.target ?? 1) pompes, environ 40 % de votre maximum) les jours sans séance, espacées dans la journée, jamais jusqu'à la fatigue. Méthode répandue (« grease the groove ») mais encore peu étudiée.")
                }
                Section {
                    CycleView(day: state.day, estimatedMax: state.estimatedMax)
                } header: {
                    Text("Comment ça avance")
                } footer: {
                    Text("Les séries sont calculées sur votre maximum estimé. La dernière se fait jusqu'au bout : si vous dépassez votre maximum, les séances suivantes montent aussitôt. Chaque cycle de 3 séances réussi ajoute 7 % (5 % passé 40 pompes, 4 % passé 70). « Difficile » : on refait la séance. Un test toutes les 6 séances recale le tout. Toujours au moins 48 h entre deux séances. Quand l'objectif est à portée : une séance légère, 3 jours de repos complet, puis le test final.")
                }
                Section {
                    PullBalanceTip()
                }
            }

            Section {
                Button("Faire un test de mon maximum") { program.scheduleTest() }
                    .disabled(state.nextIsTest || state.completed)
                Button("Modifier l'objectif ou les jours") { showSetup = true }
                Button("Arrêter le programme", role: .destructive) { confirmStop = true }
            }
        }
    }
}

/// Cycle de 3 séances d'intensité croissante, avec le jour en cours.
struct CycleView: View {
    let day: Int
    let estimatedMax: Int

    var body: some View {
        HStack(spacing: 8) {
            ForEach(1...3, id: \.self) { d in
                let plan = ProgramEngine.session(max: estimatedMax, day: d)
                VStack(spacing: 4) {
                    Text("Jour \(d)")
                        .font(.caption.bold())
                        .foregroundStyle(d == day ? Color.accentOrange : .secondary)
                    Text("\(plan.totalTarget)")
                        .font(.title3.bold())
                        .monospacedDigit()
                    Text("pompes")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(d == day ? Color.softOrange : Color.clear, in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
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
                    Text("3 jours conseillés, par exemple lundi, mercredi et vendredi. L'app garde toujours au moins 48 h entre deux séances : avec plus de jours cochés, certains deviennent des jours de repos.")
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
                             ? "Premières séries calculées sur \(currentMax) pompes."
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
                        .background(selected ? Color.accentOrange : Color.secondary.opacity(0.15), in: Circle())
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

/// Le programme en entier à l'instant T : séances faites, puis projection jusqu'au test final
/// (si chaque séance est réussie ; recalculée après chaque séance).
struct ProgramPlanView: View {
    @Environment(ProgramStore.self) private var program
    @Query(sort: \WorkoutSession.startedAt) private var sessions: [WorkoutSession]

    private var calendar: Calendar { .app }

    private enum Row: Identifiable {
        case done(WorkoutSession)
        case planned(Int, ProjectedSession)

        var id: String {
            switch self {
            case .done(let s): "d-\(s.id)"
            case .planned(let i, _): "p-\(i)"
            }
        }

        var date: Date {
            switch self {
            case .done(let s): s.startedAt
            case .planned(_, let p): p.date
            }
        }
    }

    var body: some View {
        Group {
            if let state = program.state {
                content(state)
            } else {
                ContentUnavailableView("Aucun programme", systemImage: "calendar")
            }
        }
        .navigationTitle("Tout le programme")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func content(_ state: ProgramState) -> some View {
        let done = sessions.filter { $0.startedAt >= state.startedAt && ($0.programLevel != nil || $0.isTest) }
        let projection = ProgramEngine.projection(state, now: Date(), calendar: calendar)
        // Premier test sans maximum connu : la suite dépend du résultat.
        let unknownStart = state.nextIsTest && state.lastTestMax == nil && done.isEmpty
        let planned = unknownStart ? Array(projection.prefix(1)) : projection
        let rows = done.map(Row.done) + planned.enumerated().map { Row.planned($0.offset, $0.element) }
        let weeks = Dictionary(grouping: rows) { calendar.dateInterval(of: .weekOfYear, for: $0.date)?.start ?? $0.date }
        return List {
            Section {
                summary(state, done: done.count, planned: planned, unknownStart: unknownStart)
            }
            ForEach(weeks.keys.sorted(), id: \.self) { week in
                Section(weekTitle(week)) {
                    ForEach(weeks[week] ?? []) { row in
                        switch row {
                        case .done(let session): doneRow(session)
                        case .planned(_, let p): plannedRow(p)
                        }
                    }
                }
            }
        }
    }

    private func summary(_ state: ProgramState, done: Int, planned: [ProjectedSession], unknownStart: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Objectif : \(state.goalReps) d'affilée")
                .font(.headline)
            if state.completed {
                Text("Objectif atteint. Bravo !")
                    .foregroundStyle(.secondary)
            } else if unknownStart {
                Text("La suite se calcule après le test du maximum.")
                    .foregroundStyle(.secondary)
            } else if let last = planned.last {
                if last.isFinalTest {
                    Text("Test final prévu \(last.date.formatted(.dateTime.weekday(.wide).day().month(.wide))) : encore \(planned.count) séance\(planned.count > 1 ? "s" : ""), environ \(weeksUntil(last.date)) semaine\(weeksUntil(last.date) > 1 ? "s" : "").")
                } else {
                    Text("Encore plus de \(planned.count) séances avant le test final.")
                }
            }
            Text("\(done) séance\(done > 1 ? "s" : "") faite\(done > 1 ? "s" : ""). Projection si chaque séance est réussie : elle se recalcule après chaque séance, selon vos résultats et votre ressenti.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func weeksUntil(_ date: Date) -> Int {
        max(1, Int((date.timeIntervalSince(Date()) / (7 * 86_400)).rounded(.up)))
    }

    private func weekTitle(_ start: Date) -> String {
        // Égalité des débuts : DateInterval.contains inclut la fin, qui est le début de la semaine suivante.
        guard let now = calendar.dateInterval(of: .weekOfYear, for: Date())?.start else { return "" }
        if start == now { return "Cette semaine" }
        if let next = calendar.date(byAdding: .weekOfYear, value: 1, to: now), start == next { return "Semaine prochaine" }
        return "Semaine du \(start.formatted(.dateTime.day().month(.wide)))"
    }

    private func doneRow(_ session: WorkoutSession) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.startedAt.formatted(.dateTime.weekday(.wide).day()))
                    .font(.subheadline.weight(.semibold))
                Text(session.isTest ? "Test : \(session.bestSet) d'affilée" : session.setReps.map(String.init).joined(separator: " · "))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(session.count)")
                .font(.subheadline.bold())
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func plannedRow(_ p: ProjectedSession) -> some View {
        let isToday = calendar.isDateInToday(p.date)
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: p.isFinalTest ? "flag.checkered" : p.plan.isTest ? "stopwatch" : p.plan.isTaper ? "leaf" : "circle")
                .foregroundStyle(isToday || p.isFinalTest ? Color.accentOrange : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(isToday ? "Aujourd'hui" : p.date.formatted(.dateTime.weekday(.wide).day()))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isToday ? Color.accentOrange : .primary)
                Text(detail(p))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !p.plan.isTest {
                Text("\(p.plan.totalTarget)")
                    .font(.subheadline.bold())
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func detail(_ p: ProjectedSession) -> String {
        if p.isFinalTest { return "Test final : le maximum d'affilée, pour valider l'objectif" }
        if p.plan.isTest { return "Test du maximum (contrôle)" }
        if p.plan.isTaper { return "Séance légère · \(p.plan.setsText) · puis 3 jours de repos" }
        return "J\(p.plan.day) · \(p.plan.setsText) · max estimé \(p.estimatedMax)"
    }
}
