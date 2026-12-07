import XCTest
@testable import PushUpCore

final class ProgramEngineTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    private func state(max: Int = 20, day: Int = 1, goal: Int = 100) -> ProgramState {
        var s = ProgramEngine.start(goalReps: goal, trainingWeekdays: [2, 4, 6], testMax: max, at: date)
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

    func testSessionsFollowEstimatedMax() {
        XCTAssertEqual(ProgramEngine.session(max: 30, day: 1).sets.map(\.target), [15, 18, 14, 14, 21])
        XCTAssertEqual(ProgramEngine.session(max: 30, day: 2).sets.map(\.target), [17, 20, 15, 15, 24])
        XCTAssertEqual(ProgramEngine.session(max: 30, day: 3).sets.map(\.target), [18, 21, 17, 17, 27])
        XCTAssertEqual(ProgramEngine.session(max: 30, day: 1).sets.map(\.isMax), [false, false, false, false, true])
        XCTAssertEqual(ProgramEngine.session(max: 1, day: 1).sets.map(\.target), [1, 1, 1, 1, 1])
    }

    func testRestGrowsWithMax() {
        XCTAssertEqual(ProgramEngine.restSeconds(forMax: 15), 60)
        XCTAssertEqual(ProgramEngine.restSeconds(forMax: 30), 75)
        XCTAssertEqual(ProgramEngine.restSeconds(forMax: 50), 90)
        XCTAssertEqual(ProgramEngine.restSeconds(forMax: 200), 120)
    }

    func testCycleRaisesMaxBySevenPercent() {
        var s = state(max: 30, day: 1)
        (s, _) = ProgramEngine.apply(setReps: perfect(s), effort: .ok, to: s, at: date)
        XCTAssertEqual([s.estimatedMax, s.day], [30, 2])
        (s, _) = ProgramEngine.apply(setReps: perfect(s), effort: .ok, to: s, at: date)
        (s, _) = ProgramEngine.apply(setReps: perfect(s), effort: .ok, to: s, at: date)
        XCTAssertEqual([s.estimatedMax, s.day], [32, 1])
        // Volume d'un cycle à l'autre : +5 à 10 %.
        let before = (1...3).map { ProgramEngine.session(max: 30, day: $0).totalTarget }.reduce(0, +)
        let after = (1...3).map { ProgramEngine.session(max: 32, day: $0).totalTarget }.reduce(0, +)
        XCTAssertGreaterThanOrEqual(Double(after) / Double(before), 1.05)
        XCTAssertLessThanOrEqual(Double(after) / Double(before), 1.10)
    }

    func testSmallMaxStillGrows() {
        var s = state(max: 4, day: 3)
        (s, _) = ProgramEngine.apply(setReps: perfect(s), effort: .ok, to: s, at: date)
        XCTAssertEqual(s.estimatedMax, 5)
    }

    func testLastSetRaisesEstimatedMax() {
        let s = state(max: 20, day: 1)
        var reps = perfect(s)
        reps[4] = 26
        let (next, _) = ProgramEngine.apply(setReps: reps, effort: .ok, to: s, at: date)
        XCTAssertEqual(next.estimatedMax, 26)
        XCTAssertEqual(next.level, ProgramEngine.startingLevel(forMax: 26))
    }

    func testEasyAndLargeMaxSkipsADay() {
        let s = state(max: 20, day: 1)
        let (next, outcome) = ProgramEngine.apply(setReps: perfect(s, bonus: 5), effort: .easy, to: s, at: date)
        XCTAssertEqual(outcome, .advanced(skippedDay: true))
        XCTAssertEqual(next.day, 3)
    }

    func testHardSuccessConsolidatesThenAddsRest() {
        var s = state(max: 20, day: 2)
        var outcome: ProgramOutcome
        (s, outcome) = ProgramEngine.apply(setReps: perfect(s), effort: .hard, to: s, at: date)
        XCTAssertEqual(outcome, .consolidate)
        XCTAssertEqual(s.day, 2)
        XCTAssertEqual(s.restBonus, 0)
        (s, outcome) = ProgramEngine.apply(setReps: perfect(s), effort: .hard, to: s, at: date)
        XCTAssertEqual(outcome, .consolidate)
        XCTAssertEqual(s.restBonus, 15)
        XCTAssertEqual(ProgramEngine.plannedSession(s).restSeconds, 75)
        (s, outcome) = ProgramEngine.apply(setReps: perfect(s), effort: .ok, to: s, at: date)
        XCTAssertEqual(outcome, .advanced(skippedDay: false))
        XCTAssertEqual([s.day, s.restBonus], [3, 0])
    }

    func testNumbersBeatHardRating() {
        let s = state(max: 20, day: 1)
        let (next, outcome) = ProgramEngine.apply(setReps: perfect(s, bonus: 6), effort: .hard, to: s, at: date)
        XCTAssertEqual(outcome, .advanced(skippedDay: false))
        XCTAssertEqual(next.estimatedMax, 20)
        XCTAssertEqual(next.day, 2)
    }

    func testNearMissRepeats() {
        let s = state(max: 20, day: 2)
        var reps = perfect(s)
        reps[1] -= 1
        let (next, outcome) = ProgramEngine.apply(setReps: reps, effort: .ok, to: s, at: date)
        XCTAssertEqual(outcome, .repeatSession)
        XCTAssertEqual(next.day, 2)
        XCTAssertEqual(next.consecutiveFailures, 0)
    }

    func testHardMissStepsBackAtOnce() {
        let s = state(max: 20, day: 2)
        var reps = perfect(s)
        reps[1] -= 1
        let (next, outcome) = ProgramEngine.apply(setReps: reps, effort: .hard, to: s, at: date)
        XCTAssertEqual(outcome, .steppedBack)
        XCTAssertEqual(next.day, 1)
    }

    func testTwoBigFailuresStepBack() {
        var s = state(max: 30, day: 1)
        var outcome: ProgramOutcome
        (s, outcome) = ProgramEngine.apply(setReps: [5, 5, 5, 5, 5], effort: .ok, to: s, at: date)
        XCTAssertEqual(outcome, .repeatSession)
        XCTAssertEqual(s.consecutiveFailures, 1)
        (s, outcome) = ProgramEngine.apply(setReps: [5, 5, 5, 5, 5], effort: .ok, to: s, at: date)
        XCTAssertEqual(outcome, .steppedBack)
        XCTAssertEqual([s.estimatedMax, s.day], [28, 1])
    }

    func testControlTestEverySixSessions() {
        var s = state(max: 8, day: 1)
        for _ in 0..<6 {
            XCTAssertFalse(s.nextIsTest)
            (s, _) = ProgramEngine.apply(setReps: perfect(s), effort: .ok, to: s, at: date)
        }
        XCTAssertTrue(s.nextIsTest)
        XCTAssertTrue(ProgramEngine.plannedSession(s).isTest)
        let (after, outcome) = ProgramEngine.apply(setReps: [22], effort: nil, to: s, at: date)
        XCTAssertEqual(outcome, .tested(max: 22, level: 4))
        XCTAssertEqual([after.estimatedMax, after.day], [22, 1])
        XCTAssertFalse(after.nextIsTest)
    }

    func testFinalTestWhenNextMaxReachesGoal() {
        // Objectif 20, max 21 au jour 2 : la série max du jour 3 vise 19, le max estimé dépasse déjà l'objectif.
        var s = state(max: 19, day: 2, goal: 20)
        var reps = perfect(s)
        reps[4] = 19
        (s, _) = ProgramEngine.apply(setReps: reps, effort: .ok, to: s, at: date)
        XCTAssertFalse(s.nextIsTest)
        (s, _) = ProgramEngine.apply(setReps: perfect(s), effort: .ok, to: s, at: date)
        // Cycle suivant : max estimé 20 = objectif. D'abord la séance légère d'affûtage, puis le test final.
        XCTAssertTrue(s.taperDue)
        XCTAssertFalse(s.nextIsTest)
        let taper = ProgramEngine.plannedSession(s)
        XCTAssertTrue(taper.isTaper)
        XCTAssertEqual(taper.sets.map(\.isMax), [false, false, false])
        // Environ la moitié du volume d'une séance normale.
        let normal = ProgramEngine.session(max: s.estimatedMax, day: 1).totalTarget
        XCTAssertLessThanOrEqual(Double(taper.totalTarget) / Double(normal), 0.55)
        var outcome: ProgramOutcome
        (s, outcome) = ProgramEngine.apply(setReps: perfect(s), effort: .ok, to: s, at: date)
        XCTAssertEqual(outcome, .tapered)
        XCTAssertTrue(s.nextIsTest)
        XCTAssertTrue(s.afterTaper)
        XCTAssertTrue(ProgramEngine.isFullRestDay(s))
        (s, outcome) = ProgramEngine.apply(setReps: [21], effort: nil, to: s, at: date)
        XCTAssertEqual(outcome, .completed(max: 21))
    }

    func testFailedFinalTestResumesTraining() {
        var s = state(max: 19, goal: 20)
        s.afterTaper = true
        s.nextIsTest = true
        (s, _) = ProgramEngine.apply(setReps: [18], effort: nil, to: s, at: date)
        XCTAssertFalse(s.afterTaper)
        XCTAssertFalse(s.taperDue)
        XCTAssertEqual([s.estimatedMax, s.day], [18, 1])
    }

    func testGrowthSlowsWithLevel() {
        XCTAssertEqual(ProgramEngine.cycleGrowth(forMax: 30), 0.07)
        XCTAssertEqual(ProgramEngine.cycleGrowth(forMax: 50), 0.05)
        XCTAssertEqual(ProgramEngine.cycleGrowth(forMax: 80), 0.04)
        for (start, expected) in [(50, 53), (80, 83)] {
            var s = state(max: start, day: 3, goal: 200)
            (s, _) = ProgramEngine.apply(setReps: perfect(s), effort: .ok, to: s, at: date)
            XCTAssertEqual(s.estimatedMax, expected)
        }
    }

    func testSessionsKeepFortyEightHoursApart() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        let monday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 9))!
        func day(_ n: Int) -> Date { calendar.date(byAdding: .day, value: n, to: monday)! }
        var s = state()
        s.trainingWeekdays = [2, 3, 4, 5, 6] // du lundi au vendredi
        s.lastSessionAt = monday
        XCTAssertFalse(ProgramEngine.isSessionDue(s, now: day(1), calendar: calendar))
        XCTAssertTrue(ProgramEngine.isSessionDue(s, now: day(2), calendar: calendar))
        XCTAssertTrue(calendar.isDate(ProgramEngine.nextSessionDay(s, now: day(0), calendar: calendar), inSameDayAs: day(2)))
        // Après l'affûtage : 3 jours de repos complet avant le test final.
        s.afterTaper = true
        s.nextIsTest = true
        XCTAssertFalse(ProgramEngine.isSessionDue(s, now: day(3), calendar: calendar))
        XCTAssertTrue(calendar.isDate(ProgramEngine.nextSessionDay(s, now: day(0), calendar: calendar), inSameDayAs: day(4)))
    }

    func testReachingGoalCompletesProgram() {
        var s = state(max: 18, day: 2, goal: 20)
        s.nextIsTest = true
        let (done, outcome) = ProgramEngine.apply(setReps: [24], effort: nil, to: s, at: date)
        XCTAssertEqual(outcome, .completed(max: 24))
        XCTAssertTrue(done.completed)
    }

    func testStartAlreadyAtGoal() {
        XCTAssertTrue(ProgramEngine.start(goalReps: 20, trainingWeekdays: [], testMax: 25, at: date).completed)
    }

    func testDecodesProgramSavedBeforeEstimatedMax() throws {
        let json = """
        {"goalReps":50,"trainingWeekdays":[2,4,6],"level":4,"day":2,"consecutiveFailures":0,"sessionsSinceTest":1,
         "nextIsTest":false,"completed":false,"startedAt":0,"bestSet":21,"lastTestMax":21}
        """
        let s = try JSONDecoder().decode(ProgramState.self, from: Data(json.utf8))
        XCTAssertEqual(s.estimatedMax, 23)
        XCTAssertEqual(s.restBonus, 0)
        let again = try JSONDecoder().decode(ProgramState.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(again, s)
    }

    func testMiniSetIsEasyAndStopsAtTarget() {
        let mini = ProgramEngine.miniSet(state(max: 30))
        XCTAssertTrue(mini.isMini)
        XCTAssertEqual(mini.sets, [SetPlan(target: 12, isMax: false)])
        XCTAssertEqual(ProgramEngine.miniSet(state(max: 1)).sets.first?.target, 1)
        var g = GuidedSessionTracker(plan: mini)
        var events: [GuidedSessionTracker.Event] = []
        for i in 1...12 { events += g.update(total: i, now: Double(i)) }
        XCTAssertTrue(g.isFinished)
        XCTAssertEqual(events.last, .finished)
    }

    func testProjectionReachesGoalWithTestsAndDates() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        let monday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 9))!
        var s = ProgramEngine.start(goalReps: 40, trainingWeekdays: [2, 4, 6], testMax: 25, at: monday)
        s.lastSessionAt = nil
        let plan = ProgramEngine.projection(s, now: monday, calendar: calendar)
        XCTAssertFalse(plan.isEmpty)
        XCTAssertTrue(calendar.isDate(plan[0].date, inSameDayAs: monday))
        XCTAssertTrue(plan.last?.isFinalTest == true)
        XCTAssertGreaterThanOrEqual(plan.last?.estimatedMax ?? 0, 40)
        XCTAssertTrue(plan.contains { $0.plan.isTest && !$0.isFinalTest }) // test de contrôle
        XCTAssertTrue(plan.allSatisfy { [2, 4, 6].contains(calendar.component(.weekday, from: $0.date)) })
        // Au moins 48 h entre deux séances, et 3 jours de repos complet entre l'affûtage et le test final.
        func gap(_ a: Date, _ b: Date) -> Int { calendar.dateComponents([.day], from: a, to: b).day ?? 0 }
        XCTAssertEqual(zip(plan, plan.dropFirst()).filter { gap($0.date, $1.date) < 2 }.count, 0)
        let taper = plan[plan.count - 2]
        XCTAssertTrue(taper.plan.isTaper)
        XCTAssertGreaterThanOrEqual(gap(taper.date, plan[plan.count - 1].date), 4)
        XCTAssertEqual(plan.filter(\.plan.isTaper).count, 1)
        // Le maximum estimé ne baisse jamais quand tout est réussi.
        XCTAssertEqual(zip(plan, plan.dropFirst()).filter { $0.estimatedMax > $1.estimatedMax }.count, 0)
    }

    func testProjectionOfCompletedProgramIsEmpty() {
        var s = state(max: 30)
        s.completed = true
        XCTAssertTrue(ProgramEngine.projection(s, now: date, calendar: .current).isEmpty)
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
        // Séance du lundi faite : la prochaine est le lundi suivant, pas aujourd'hui.
        let after = ProgramEngine.nextSessionDay(s, now: monday.addingTimeInterval(3600), calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.day], from: calendar.startOfDay(for: monday), to: after).day, 7)
        s.lastSessionAt = nil
        XCTAssertTrue(calendar.isDate(ProgramEngine.nextSessionDay(s, now: monday, calendar: calendar), inSameDayAs: monday))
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
