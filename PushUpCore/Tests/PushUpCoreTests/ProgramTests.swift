import XCTest
@testable import PushUpCore

final class ProgramEngineTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    private func state(level: Int = 3, day: Int = 1, goal: Int = 100) -> ProgramState {
        var s = ProgramEngine.start(goalReps: goal, trainingWeekdays: [2, 4, 6], testMax: 15, at: date)
        s.level = level
        s.day = day
        return s
    }

    /// Réalise exactement la séance prévue (+ `bonus` sur la série max).
    private func perfect(_ s: ProgramState, bonus: Int = 0) -> [Int] {
        let plan = ProgramEngine.plannedSession(s)
        return plan.sets.map { $0.target + ($0.isMax ? bonus : 0) }
    }

    func testStartingLevels() {
        XCTAssertEqual(ProgramEngine.startingLevel(forMax: 0), 1)
        XCTAssertEqual(ProgramEngine.startingLevel(forMax: 5), 1)
        XCTAssertEqual(ProgramEngine.startingLevel(forMax: 6), 2)
        XCTAssertEqual(ProgramEngine.startingLevel(forMax: 20), 3)
        XCTAssertEqual(ProgramEngine.startingLevel(forMax: 45), 7)
        XCTAssertEqual(ProgramEngine.startingLevel(forMax: 76), 10)
    }

    func testSessionShape() {
        let plan = ProgramEngine.session(level: 4, day: 2)
        XCTAssertEqual(plan.sets.map(\.target), [16, 18, 14, 14, 18])
        XCTAssertEqual(plan.sets.map(\.isMax), [false, false, false, false, true])
        XCTAssertEqual(plan.restSeconds, 75)
    }

    func testSuccessAdvancesDayThenLevel() {
        var s = state(level: 3, day: 1)
        (s, _) = ProgramEngine.apply(setReps: perfect(s), effort: .ok, to: s, at: date)
        XCTAssertEqual([s.level, s.day], [3, 2])
        (s, _) = ProgramEngine.apply(setReps: perfect(s), effort: .ok, to: s, at: date)
        (s, _) = ProgramEngine.apply(setReps: perfect(s), effort: .ok, to: s, at: date)
        XCTAssertEqual([s.level, s.day], [4, 1])
    }

    func testEasyAndLargeMaxSkipsADay() {
        let s = state(level: 3, day: 1)
        let (next, outcome) = ProgramEngine.apply(setReps: perfect(s, bonus: 5), effort: .easy, to: s, at: date)
        XCTAssertEqual(outcome, .advanced(skippedDay: true))
        XCTAssertEqual([next.level, next.day], [3, 3])
    }

    func testNearMissRepeats() {
        let s = state(level: 3, day: 2)
        var reps = perfect(s)
        reps[1] -= 1 // 11 au lieu de 12 : moins de 20 % d'écart
        let (next, outcome) = ProgramEngine.apply(setReps: reps, effort: .hard, to: s, at: date)
        XCTAssertEqual(outcome, .repeatSession)
        XCTAssertEqual([next.level, next.day], [3, 2])
        XCTAssertEqual(next.consecutiveFailures, 0)
    }

    func testTwoBigFailuresStepBack() {
        var s = state(level: 4, day: 1)
        var outcome: ProgramOutcome
        (s, outcome) = ProgramEngine.apply(setReps: [5, 5, 5, 5, 5], effort: .hard, to: s, at: date)
        XCTAssertEqual(outcome, .repeatSession)
        XCTAssertEqual(s.consecutiveFailures, 1)
        (s, outcome) = ProgramEngine.apply(setReps: [5, 5, 5, 5, 5], effort: .hard, to: s, at: date)
        XCTAssertEqual(outcome, .steppedBack)
        XCTAssertEqual([s.level, s.day], [3, 3])
    }

    func testControlTestEverySixSessions() {
        var s = state(level: 2, day: 1)
        for _ in 0..<6 {
            XCTAssertFalse(s.nextIsTest)
            (s, _) = ProgramEngine.apply(setReps: perfect(s), effort: .ok, to: s, at: date)
        }
        XCTAssertTrue(s.nextIsTest)
        XCTAssertTrue(ProgramEngine.plannedSession(s).isTest)
        let (after, outcome) = ProgramEngine.apply(setReps: [22], effort: nil, to: s, at: date)
        XCTAssertEqual(outcome, .tested(max: 22, level: 4))
        XCTAssertEqual([after.level, after.day], [4, 1])
        XCTAssertFalse(after.nextIsTest)
    }

    func testFinalTestWhenNextMaxReachesGoal() {
        // Objectif 20 : la série max de niveau 4 J3 vise 20.
        var s = state(level: 4, day: 2, goal: 20)
        (s, _) = ProgramEngine.apply(setReps: perfect(s), effort: .ok, to: s, at: date)
        XCTAssertTrue(s.nextIsTest)
    }

    func testReachingGoalCompletesProgram() {
        var s = state(level: 4, day: 2, goal: 20)
        s.nextIsTest = true
        let (done, outcome) = ProgramEngine.apply(setReps: [24], effort: nil, to: s, at: date)
        XCTAssertEqual(outcome, .completed(max: 24))
        XCTAssertTrue(done.completed)
    }

    func testStartAlreadyAtGoal() {
        XCTAssertTrue(ProgramEngine.start(goalReps: 20, trainingWeekdays: [], testMax: 25, at: date).completed)
    }

    func testInactivityTriggersTest() {
        var s = state()
        s.lastSessionAt = date
        XCTAssertFalse(ProgramEngine.checkInactivity(s, now: date.addingTimeInterval(5 * 86_400)).nextIsTest)
        XCTAssertTrue(ProgramEngine.checkInactivity(s, now: date.addingTimeInterval(20 * 86_400)).nextIsTest)
    }

    func testSessionDueOnTrainingDayOnly() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        let monday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 9))!
        let tuesday = calendar.date(byAdding: .day, value: 1, to: monday)!
        var s = state()
        s.trainingWeekdays = [2] // lundi
        XCTAssertTrue(ProgramEngine.isSessionDue(s, now: monday, calendar: calendar))
        XCTAssertFalse(ProgramEngine.isSessionDue(s, now: tuesday, calendar: calendar))
        s.lastSessionAt = monday
        XCTAssertFalse(ProgramEngine.isSessionDue(s, now: monday.addingTimeInterval(3600), calendar: calendar))
        let next = ProgramEngine.nextTrainingDay(from: tuesday, weekdays: [2], calendar: calendar)
        XCTAssertEqual(calendar.component(.weekday, from: next), 2)
    }
}

final class ReminderPlannerTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris")!
        return c
    }()

    /// Lundi 7 décembre 2026, 12 h.
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 12))! }

    func testEveryDay() {
        let dates = ReminderPlanner.occurrences(minutes: 18 * 60, weekdays: [], daysAhead: 7, now: now, calendar: calendar, skipToday: false)
        XCTAssertEqual(dates.count, 7)
        XCTAssertEqual(calendar.component(.hour, from: dates[0]), 18)
        XCTAssertTrue(calendar.isDate(dates[0], inSameDayAs: now))
    }

    func testPastTimeTodayIsSkipped() {
        let dates = ReminderPlanner.occurrences(minutes: 8 * 60, weekdays: [], daysAhead: 7, now: now, calendar: calendar, skipToday: false)
        XCTAssertEqual(dates.count, 6)
        XCTAssertFalse(calendar.isDate(dates[0], inSameDayAs: now))
    }

    func testSkipTodayWhenGoalReached() {
        let dates = ReminderPlanner.occurrences(minutes: 18 * 60, weekdays: [], daysAhead: 7, now: now, calendar: calendar, skipToday: true)
        XCTAssertEqual(dates.count, 6)
    }

    func testSelectedWeekdays() {
        // Lundi, mercredi, vendredi sur 14 jours, à partir d'un lundi midi avec rappel à 18 h : 6 rappels.
        let dates = ReminderPlanner.occurrences(minutes: 18 * 60, weekdays: [2, 4, 6], daysAhead: 14, now: now, calendar: calendar, skipToday: false)
        XCTAssertEqual(dates.count, 6)
        XCTAssertTrue(dates.allSatisfy { [2, 4, 6].contains(calendar.component(.weekday, from: $0)) })
    }

    func testMinutesPrecision() {
        let dates = ReminderPlanner.occurrences(minutes: 7 * 60 + 45, weekdays: [], daysAhead: 2, now: now, calendar: calendar, skipToday: false)
        XCTAssertEqual(calendar.component(.minute, from: dates[0]), 45)
    }
}

final class GuidedSessionTrackerTests: XCTestCase {
    private let plan = PlannedSession(
        isTest: false, level: 1, day: 1,
        sets: [SetPlan(target: 3, isMax: false), SetPlan(target: 2, isMax: false), SetPlan(target: 2, isMax: true)],
        restSeconds: 60
    )

    func testRunsThroughSetsAndRests() {
        var g = GuidedSessionTracker(plan: plan)
        var t = 0.0
        var total = 0
        var events: [GuidedSessionTracker.Event] = []
        func rep() { total += 1; t += 1.5; events += g.update(total: total, now: t) }

        rep(); rep(); rep()
        XCTAssertEqual(events.last, .setCompleted(index: 0, reps: 3, isLast: false))
        XCTAssertEqual(g.restRemaining(now: t), 60)

        // Pompes pendant le repos : ignorées.
        rep()
        t += 60
        events += g.update(total: total, now: t)
        XCTAssertEqual(events.last, .restOver(nextIndex: 1))
        XCTAssertEqual(g.currentCount, 0)

        rep(); rep()
        XCTAssertEqual(g.setReps, [3, 2])
        t += 61
        events += g.update(total: total, now: t)

        // Série max : minimum 2, on en fait 4, puis 8 s sans pompe.
        rep(); rep(); rep(); rep()
        XCTAssertFalse(g.isFinished)
        t += 9
        events += g.update(total: total, now: t)
        XCTAssertTrue(g.isFinished)
        XCTAssertEqual(g.setReps, [3, 2, 4])
        XCTAssertEqual(events.last, .finished)
    }

    func testSetEndsAfterLongIdleEvenIfTargetMissed() {
        var g = GuidedSessionTracker(plan: plan)
        _ = g.update(total: 1, now: 1)
        _ = g.update(total: 2, now: 2)
        XCTAssertEqual(g.update(total: 2, now: 18), [.setCompleted(index: 0, reps: 2, isLast: false)])
    }

    func testNoAutoEndBeforeFirstRep() {
        var g = GuidedSessionTracker(plan: plan)
        XCTAssertEqual(g.update(total: 0, now: 100), [])
        XCTAssertEqual(g.phase, .counting)
    }

    func testManualEndAndSkipRest() {
        var g = GuidedSessionTracker(plan: plan)
        _ = g.update(total: 1, now: 1)
        XCTAssertEqual(g.endSet(now: 2), [.setCompleted(index: 0, reps: 1, isLast: false)])
        XCTAssertEqual(g.skipRest(), [.restOver(nextIndex: 1)])
        _ = g.update(total: 2, now: 3)
        XCTAssertEqual(g.resultReps, [1, 1])
    }

    func testTestSessionIsOneMaxSet() {
        var g = GuidedSessionTracker(plan: .test(level: 1))
        for i in 1...12 { _ = g.update(total: i, now: Double(i)) }
        XCTAssertEqual(g.update(total: 12, now: 21), [.setCompleted(index: 0, reps: 12, isLast: true), .finished])
    }
}
