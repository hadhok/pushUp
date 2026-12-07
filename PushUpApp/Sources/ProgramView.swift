import PushUpCore
import SwiftUI

/// Page « Programme » (ouverte depuis Profil) : objectif, niveau, modifications.
/// Les séances se lancent depuis l'onglet Aujourd'hui.
struct ProgramView: View {
    @Environment(ProgramStore.self) private var program
    @State private var showSetup = false
    @State private var confirmStop = false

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
                    Label("Le programme s'adapte à vos résultats", systemImage: "arrow.triangle.branch")
                }
                PrimaryButton(title: "Créer mon programme") { showSetup = true }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
    }

    private func overview(_ state: ProgramState) -> some View {
        let plan = ProgramEngine.plannedSession(state)
        let nextDay = ProgramEngine.nextTrainingDay(from: Date(), weekdays: state.trainingWeekdays, calendar: .app)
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
                            Text("Niveau").font(.caption).foregroundStyle(.secondary)
                            Text("\(state.level) / \(ProgramEngine.levelCount)").font(.title2.bold()).monospacedDigit()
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
                    LabeledContent("Au programme", value: plan.isTest ? "Test du maximum" : plan.sets.map { $0.isMax ? "\($0.target)+" : "\($0.target)" }.joined(separator: " · "))
                    LabeledContent("Jours", value: WeekdayFormatting.describe(state.trainingWeekdays))
                } footer: {
                    Text("La séance se lance depuis l'onglet Aujourd'hui.")
                }
                Section("Niveaux") {
                    LevelMap(current: state.level, day: state.day)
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

/// Carte des 10 niveaux, avec le niveau et le jour en cours.
struct LevelMap: View {
    let current: Int
    let day: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(1...ProgramEngine.levelCount, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(level < current ? Color.ringOrange : level == current ? Color.ringOrange.opacity(0.55) : Color.secondary.opacity(0.2))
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
