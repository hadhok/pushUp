import Foundation
import Observation
import PushUpCore

/// Programme actif, enregistré en JSON dans UserDefaults.
@MainActor
@Observable
final class ProgramStore {
    static let shared = ProgramStore()

    private(set) var state: ProgramState?

    private init() {
        state = Self.load()
    }

    static func load() -> ProgramState? {
        guard let data = UserDefaults.standard.data(forKey: SettingsKey.programState) else { return nil }
        return try? JSONDecoder().decode(ProgramState.self, from: data)
    }

    private func save() {
        if let state, let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: SettingsKey.programState)
        } else {
            UserDefaults.standard.removeObject(forKey: SettingsKey.programState)
        }
    }

    var plannedSession: PlannedSession? {
        state.map { ProgramEngine.plannedSession($0) }
    }

    /// Démarre un programme. `testMax` nil : la première séance est le test.
    func start(goalReps: Int, trainingWeekdays: [Int], testMax: Int?) {
        var s = ProgramEngine.start(goalReps: goalReps, trainingWeekdays: trainingWeekdays, testMax: testMax ?? 0, at: Date())
        if testMax == nil {
            s.nextIsTest = true
            s.lastTestMax = nil
            s.completed = false
        }
        state = s
        save()
    }

    func update(goalReps: Int, trainingWeekdays: [Int]) {
        guard var s = state else { return }
        if goalReps != s.goalReps, s.taperDue || s.afterTaper {
            // Nouvel objectif : l'affûtage prévu pour l'ancien n'a plus lieu d'être (recalculé à la séance suivante).
            if s.afterTaper { s.nextIsTest = false }
            s.taperDue = false
            s.afterTaper = false
        }
        s.goalReps = goalReps
        s.trainingWeekdays = trainingWeekdays
        s.completed = s.bestSet >= goalReps
        state = s
        save()
    }

    @discardableResult
    func record(setReps: [Int], effort: Effort?) -> ProgramOutcome? {
        guard let s = state else { return nil }
        let (next, outcome) = ProgramEngine.apply(setReps: setReps, effort: effort, to: s, at: Date())
        state = next
        save()
        return outcome
    }

    func scheduleTest() {
        guard var s = state else { return }
        s.nextIsTest = true
        state = s
        save()
    }

    func checkInactivity() {
        guard let s = state else { return }
        let checked = ProgramEngine.checkInactivity(s, now: Date())
        if checked != s {
            state = checked
            save()
        }
    }

    func stop() {
        state = nil
        save()
    }
}

extension ProgramStore {
    /// Relit le programme enregistré (après la restauration d'une sauvegarde).
    func reload() { state = Self.load() }
}
