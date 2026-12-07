import PushUpCore
import SwiftUI

/// Premier lancement en 3 étapes courtes : objectif du jour, niveau (programme), rappel.
struct OnboardingView: View {
    let onDone: () -> Void

    @Environment(ProgramStore.self) private var program
    @Environment(ReminderStore.self) private var reminders
    @AppStorage(SettingsKey.dailyGoal) private var goal = Defaults.dailyGoal

    @State private var step = 0
    @State private var dailyGoal = 50
    @State private var level = 1
    @State private var reminderTime = Calendar.app.date(bySettingHour: 18, minute: 0, second: 0, of: Date()) ?? Date()

    private struct Option {
        let value: Int
        let title: String
        let hint: String
    }

    private let goals = [
        Option(value: 20, title: "20 par jour", hint: "Pour démarrer"),
        Option(value: 50, title: "50 par jour", hint: "Régulier"),
        Option(value: 100, title: "100 par jour", hint: "Ambitieux"),
        Option(value: 200, title: "200 par jour", hint: "Costaud"),
    ]

    /// Niveau → (maximum estimé, objectif du programme).
    private let levels = [
        (title: "0 à 5", hint: "Je débute", max: 3, goal: 20),
        (title: "5 à 15", hint: "Quelques-unes", max: 10, goal: 50),
        (title: "15 à 30", hint: "À l'aise", max: 20, goal: 75),
        (title: "Plus de 30", hint: "Confirmé", max: 35, goal: 100),
    ]

    private let stepNames = ["votre objectif", "votre niveau", "un rappel"]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                if step > 0 {
                    Button("Retour") { withAnimation { step -= 1 } }
                        .tint(Color.accentOrange)
                }
                Spacer()
            }
            .frame(height: 22)
            SegmentBar(count: 3, filled: step + 1, height: 5, filledColor: .accentOrange, emptyColor: Color(.systemFill))

            switch step {
            case 0: goalStep
            case 1: levelStep
            default: reminderStep
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(.systemGroupedBackground))
        .interactiveDismissDisabled()
    }

    private func title(_ text: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow(text: "Étape \(step + 1) sur 3 · \(stepNames[step])")
            Text(text)
                .font(.title.weight(.heavy))
                .fixedSize(horizontal: false, vertical: true)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 1. Objectif du jour

    private var goalStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            title("Combien de pompes par jour ?", "Au total, en une ou plusieurs fois. Vous pourrez le changer à tout moment.")
            VStack(spacing: 10) {
                ForEach(goals, id: \.value) { option in
                    ChoiceCard(selected: dailyGoal == option.value, action: { dailyGoal = option.value }) {
                        OptionRow(title: option.title, hint: option.hint)
                    }
                }
            }
            Spacer(minLength: 0)
            PrimaryButton(title: "Continuer") {
                goal = dailyGoal
                withAnimation { step = 1 }
            }
        }
    }

    // MARK: - 2. Niveau → programme

    private var levelStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            title("Combien de pompes faites-vous d'affilée ?", "Une estimation suffit : votre programme s'ajuste dès les premières séances.")
            VStack(spacing: 10) {
                ForEach(levels.indices, id: \.self) { i in
                    ChoiceCard(selected: level == i, action: { level = i }) {
                        OptionRow(title: levels[i].title, hint: levels[i].hint)
                    }
                }
            }
            VStack(spacing: 4) {
                Button("Je ne sais pas : faire un test") { startProgram(testMax: nil) }
                Button("Pas de programme pour l'instant") { withAnimation { step = 2 } }
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline.weight(.semibold))
            .tint(Color.accentOrange)
            .frame(maxWidth: .infinity)
            Spacer(minLength: 0)
            PrimaryButton(title: "Continuer") { startProgram(testMax: levels[level].max) }
        }
    }

    private func startProgram(testMax: Int?) {
        program.start(goalReps: levels[level].goal, trainingWeekdays: [2, 4, 6], testMax: testMax)
        withAnimation { step = 2 }
    }

    // MARK: - 3. Rappel

    private var reminderStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            title("Un rappel chaque jour ?", "Une notification à l'heure choisie, sautée les jours où l'objectif est déjà atteint.")
            DatePicker("Heure du rappel", selection: $reminderTime, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .card(padding: 8, radius: 20)
            Spacer(minLength: 0)
            PrimaryButton(title: "Activer le rappel") {
                Task {
                    if await ReminderScheduler.requestAuthorization() {
                        let c = Calendar.app.dateComponents([.hour, .minute], from: reminderTime)
                        reminders.upsert(Reminder(kind: .time, minutes: (c.hour ?? 18) * 60 + (c.minute ?? 0)))
                        ReminderScheduler.refreshAll(todayTotal: 0)
                    }
                    onDone()
                }
            }
            Button("Plus tard", action: onDone)
                .font(.subheadline.weight(.semibold))
                .tint(Color.accentOrange)
                .frame(maxWidth: .infinity)
        }
    }
}

private struct OptionRow: View {
    let title: String
    let hint: String

    var body: some View {
        HStack {
            Text(title)
                .font(.title3.bold())
                .foregroundStyle(.primary)
            Spacer()
            Text(hint)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}
