import XCTest
@testable import PushUpCore

/// Signal de hauteur de tête synthétique : segments de maintien et d'oscillations.
private struct TrackBuilder {
    var samples: [(t: Double, y: Double)] = []
    var t = 0.0
    let base = 500.0
    let dt = 1 / 30.0

    mutating func hold(_ seconds: Double) {
        let end = t + seconds
        while t < end {
            samples.append((t, base))
            t += dt
        }
    }

    mutating func reps(_ n: Int, amplitude: Double, duration: Double = 1.4, amplitudeEnd: Double? = nil, durationEnd: Double? = nil) {
        for i in 0..<n {
            let f = Double(i) / Double(max(1, n - 1))
            let a = amplitudeEnd.map { amplitude + ($0 - amplitude) * f } ?? amplitude
            let d = durationEnd.map { duration + ($0 - duration) * f } ?? duration
            let start = t
            while t < start + d {
                let phase = (t - start) / d
                samples.append((t, base - a * (0.5 - 0.5 * cos(2 * .pi * phase))))
                t += dt
            }
        }
    }
}

final class CalibrationTests: XCTestCase {
    private func run(_ track: TrackBuilder, calibration: Double?) -> CalibratedRepCounter {
        var counter = CalibratedRepCounter(calibration: calibration)
        for s in track.samples { _ = counter.process(s.y, referenceLength: 1000, at: s.t) }
        return counter
    }

    func testLearnsAmplitudeWithoutCalibration() {
        var track = TrackBuilder()
        track.hold(1)
        track.reps(8, amplitude: 200)
        track.hold(1)
        let counter = run(track, calibration: nil)
        XCTAssertEqual(counter.count, 8)
        XCTAssertEqual(counter.state, .calibrated)
        XCTAssertEqual(counter.learnedAmplitude(referenceLength: 1000) ?? 0, 0.2, accuracy: 0.03)
    }

    func testStateBeforeAnyRep() {
        let counter = CalibratedRepCounter(calibration: nil)
        XCTAssertEqual(counter.state, .learning(done: 0, needed: 3))
        XCTAssertEqual(CalibratedRepCounter(calibration: 0.2).state, .remembered)
    }

    func testRememberedCalibrationIgnoresSmallMovementAtStart() {
        var track = TrackBuilder()
        track.hold(1)
        track.reps(1, amplitude: 50)   // petit mouvement en se mettant en place
        track.hold(1)
        track.reps(8, amplitude: 200)
        track.hold(1)
        XCTAssertEqual(run(track, calibration: nil).count, 9, "sans calibrage, le petit mouvement compte")
        let calibrated = run(track, calibration: 0.2)
        XCTAssertEqual(calibrated.count, 8)
        XCTAssertEqual(calibrated.calibration ?? 0, 0.2, accuracy: 1e-9)
    }

    func testTooDemandingCalibrationFallsBackToWitness() {
        var track = TrackBuilder()
        track.hold(1)
        track.reps(8, amplitude: 100)  // iPhone plus loin : pompes deux fois moins amples dans l'image
        track.hold(1)
        let counter = run(track, calibration: 0.5)
        XCTAssertEqual(counter.count, 8)
        XCTAssertNil(counter.calibration)
    }

    func testResetKeepsLearnedCalibration() {
        var track = TrackBuilder()
        track.hold(1)
        track.reps(6, amplitude: 200)
        track.hold(1)
        var counter = run(track, calibration: nil)
        counter.reset(referenceLength: 1000)
        XCTAssertEqual(counter.count, 0)
        XCTAssertEqual(counter.state, .remembered)
        XCTAssertEqual(counter.calibration ?? 0, 0.2, accuracy: 0.03)
    }

    func testLastRepTiming() {
        var track = TrackBuilder()
        track.hold(1)
        track.reps(3, amplitude: 200, duration: 2)
        track.hold(1)
        let counter = run(track, calibration: nil)
        let rep = try! XCTUnwrap(counter.lastRep)
        XCTAssertGreaterThan(rep.duration, 1)
        XCTAssertLessThanOrEqual(rep.duration, 2.05)
        XCTAssertEqual(rep.amplitude, 200, accuracy: 10)
    }

    func testPipelineReportsRepSamples() {
        var track = TrackBuilder()
        track.hold(1)
        track.reps(5, amplitude: 200)
        track.hold(1)
        var pipeline = FloorPushUpPipeline()
        var reps: [RepSample] = []
        // Signal « au sol » : distance = 100 / taille du visage. On convertit la hauteur en taille de visage.
        for s in track.samples {
            let out = pipeline.process(faceSize: 100 / (s.y + 200), at: s.t)
            if let rep = out.rep { reps.append(rep) }
        }
        XCTAssertEqual(pipeline.counter.count, reps.count)
        XCTAssertEqual(reps.count, 5)
    }
}

final class SessionAnalysisTests: XCTestCase {
    private func samples(_ n: Int, duration: (Int) -> Double, amplitude: (Int) -> Double? = { _ in 0.2 }, gap: Double = 1.5) -> [RepSample] {
        var t = 0.0
        return (0..<n).map { i in
            t += gap
            return RepSample(time: t, duration: duration(i), amplitude: amplitude(i))
        }
    }

    func testTooFewReps() {
        XCTAssertNil(SessionAnalysis.analyze(samples(2, duration: { _ in 1 })))
    }

    func testSteadySession() {
        let a = try! XCTUnwrap(SessionAnalysis.analyze(samples(12, duration: { _ in 1.2 })))
        XCTAssertEqual(a.cadence, 40, accuracy: 0.01)
        XCTAssertEqual(a.slowdown ?? 1, 0, accuracy: 1e-9)
        XCTAssertEqual(a.amplitudeChange ?? 1, 0, accuracy: 1e-9)
        XCTAssertEqual(a.pauseCount, 0)
        XCTAssertTrue(a.insights.contains { $0.text.contains("régulier") })
    }

    func testFatigueAndShallowerReps() {
        let a = try! XCTUnwrap(SessionAnalysis.analyze(samples(
            12, duration: { 1 + Double($0) * 0.1 }, amplitude: { 0.2 - Double($0) * 0.01 }
        )))
        XCTAssertGreaterThan(a.slowdown ?? 0, 0.5)
        XCTAssertLessThan(a.amplitudeChange ?? 0, -0.3)
        XCTAssertTrue(a.insights.contains { $0.tone == .advice && $0.text.contains("lentes") })
        XCTAssertTrue(a.insights.contains { $0.tone == .advice && $0.text.contains("Amplitude") })
        XCTAssertEqual(a.relativeAmplitudes.count, 12)
    }

    func testPausesWithinASetButNotBetweenSets() {
        var reps = samples(6, duration: { _ in 1 })
        reps[3].time += 6        // pause dans la série
        for i in 4..<6 { reps[i].time += 6 }
        var guided = samples(6, duration: { _ in 1 })
        for i in 3..<6 {
            guided[i].set = 1
            guided[i].time += 60  // repos entre deux séries : pas une pause
        }
        XCTAssertEqual(SessionAnalysis.analyze(reps)?.pauseCount, 1)
        XCTAssertEqual(SessionAnalysis.analyze(guided)?.pauseCount, 0)
    }

    func testScoreDrop() {
        var reps = samples(9, duration: { _ in 1 }, amplitude: { _ in nil })
        for i in reps.indices { reps[i].score = 95 - i * 4 }
        let a = try! XCTUnwrap(SessionAnalysis.analyze(reps))
        XCTAssertNil(a.amplitudeChange)
        XCTAssertEqual(a.scoreChange ?? 0, -24, accuracy: 1e-9)
        XCTAssertTrue(a.insights.contains { $0.text.contains("technique") })
    }

    func testSlowEndOfLastSetIsSeenDespiteSetStarts() {
        // 2 séries de 15 ; la 1re pompe de chaque série dure longtemps (mise en place) ; la fin de la
        // dernière série ralentit nettement.
        var reps: [RepSample] = []
        var t = 0.0
        for set in 0..<2 {
            for i in 0..<15 {
                var d = 1.0
                if i == 0 { d = set == 0 ? 3.5 : 23 }
                if set == 1 && i >= 10 { d = 1.6 }
                t += max(d, 1)
                reps.append(RepSample(time: t, duration: d, set: set))
            }
            t += 75
        }
        let a = try! XCTUnwrap(SessionAnalysis.analyze(reps, setReps: [15, 15]))
        XCTAssertGreaterThan(a.slowdown ?? 0, 0.2)
        XCTAssertLessThanOrEqual(a.slowestDuration, SessionAnalysis.maxRepDuration)
        XCTAssertTrue(a.insights.contains { $0.text.contains("lentes") })
    }

    func testRestMovementsAreLeftOut() {
        // 2 séries de 3 pompes ; pendant le repos, 2 mouvements parasites enregistrés avec la série 1.
        var reps: [RepSample] = []
        for i in 0..<3 { reps.append(RepSample(time: Double(i) * 1.5, duration: 1.5, set: 0)) }
        reps.append(RepSample(time: 30, duration: 20, set: 0))
        reps.append(RepSample(time: 55, duration: 6, set: 0))
        for i in 0..<3 { reps.append(RepSample(time: 90 + Double(i) * 1.5, duration: 1.5, set: 1)) }
        let a = try! XCTUnwrap(SessionAnalysis.analyze(reps, setReps: [3, 3]))
        XCTAssertEqual(a.repCount, 6)
        XCTAssertEqual(a.pauseCount, 0)
        XCTAssertEqual(a.slowestDuration, 1.5)
        // Séance libre : rien n'est écarté.
        XCTAssertEqual(SessionAnalysis.countedReps(reps, setReps: []).count, 8)
    }
}

final class AchievementTests: XCTestCase {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2
        return c
    }()

    /// Lundi 7 décembre 2026.
    private func day(_ offset: Int, hour: Int = 12) -> Date {
        let monday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: hour))!
        return calendar.date(byAdding: .day, value: offset, to: monday)!
    }

    private func status(_ id: String, _ statuses: [BadgeStatus]) -> BadgeStatus {
        statuses.first { $0.badge.id == id }!
    }

    func testBadgeIdsAreUnique() {
        XCTAssertEqual(Set(BadgeEngine.all.map(\.id)).count, BadgeEngine.all.count)
    }

    func testTotalAndSetBadgesAreDatedWhenReached() {
        let records = [
            BadgeRecord(date: day(0), count: 60, bestSet: 25),
            BadgeRecord(date: day(1), count: 60, bestSet: 32),
        ]
        let s = BadgeEngine.evaluate(records, goal: 50, calendar: calendar)
        XCTAssertEqual(status("first", s).unlockedAt, day(0))
        XCTAssertEqual(status("total.100", s).unlockedAt, day(1))
        XCTAssertEqual(status("set.20", s).unlockedAt, day(0))
        XCTAssertEqual(status("set.30", s).unlockedAt, day(1))
        XCTAssertNil(status("set.50", s).unlockedAt)
        XCTAssertEqual(status("set.50", s).value, 32)
        XCTAssertEqual(status("total.500", s).progress, 120.0 / 500, accuracy: 1e-9)
    }

    func testManualEntriesDoNotCountForSetBadges() {
        let s = BadgeEngine.evaluate([BadgeRecord(date: day(0), count: 100, bestSet: 0)], goal: 50, calendar: calendar)
        XCTAssertNotNil(status("day.100", s).unlockedAt)
        XCTAssertNil(status("set.10", s).unlockedAt)
    }

    func testStreakAndPerfectWeek() {
        let records = (0..<7).map { BadgeRecord(date: day($0), count: 50, bestSet: 20) }
        let s = BadgeEngine.evaluate(records, goal: 50, calendar: calendar)
        XCTAssertEqual(status("streak.3", s).unlockedAt, day(2))
        XCTAssertEqual(status("streak.7", s).unlockedAt, day(6))
        XCTAssertEqual(status("perfectWeek", s).unlockedAt, day(6))
        XCTAssertNil(status("streak.14", s).unlockedAt)
        XCTAssertEqual(status("streak.14", s).value, 7)
    }

    func testSixDaysIsNotAPerfectWeek() {
        let records = (0..<6).map { BadgeRecord(date: day($0), count: 50, bestSet: 20) }
        XCTAssertNil(status("perfectWeek", BadgeEngine.evaluate(records, goal: 50, calendar: calendar)).unlockedAt)
    }

    func testTimeAndProgramBadges() {
        let records = [
            BadgeRecord(date: day(0, hour: 6), count: 15, bestSet: 15),
            BadgeRecord(date: day(0, hour: 23), count: 5, bestSet: 5),
            BadgeRecord(date: day(1), count: 30, bestSet: 10, programLevel: 5),
        ]
        let s = BadgeEngine.evaluate(records, goal: 50, programCompletions: [day(3)], calendar: calendar)
        XCTAssertEqual(status("early", s).unlockedAt, day(0, hour: 6))
        XCTAssertNil(status("late", s).unlockedAt, "moins de 10 pompes")
        XCTAssertEqual(status("level.5", s).unlockedAt, day(1))
        XCTAssertNil(status("level.8", s).unlockedAt)
        XCTAssertEqual(status("program.done", s).unlockedAt, day(3))
    }

    func testMonthlyTarget() {
        XCTAssertEqual(ChallengeEngine.monthlyTarget(goal: 50), 1000)
        XCTAssertEqual(ChallengeEngine.monthlyTarget(goal: 33), 700)
        XCTAssertEqual(ChallengeEngine.monthlyTarget(goal: 5), 300)
    }

    func testCurrentChallenges() {
        let records = [
            BadgeRecord(date: day(-14), count: 40, bestSet: 40),   // 23 novembre : record avant ce mois
            BadgeRecord(date: day(0), count: 50, bestSet: 30),
            BadgeRecord(date: day(1), count: 60, bestSet: 41),
            BadgeRecord(date: day(2), count: 10, bestSet: 10),
        ]
        let c = ChallengeEngine.current(records, goal: 50, today: day(2), calendar: calendar)
        let week = c.first { $0.kind == .weeklyRegularity }!
        XCTAssertEqual(week.value, 2)
        XCTAssertEqual(week.target, 5)
        let month = c.first { $0.kind == .monthlyVolume }!
        XCTAssertEqual(month.value, 120)
        XCTAssertEqual(month.target, 1000)
        let record = c.first { $0.kind == .monthlyRecord }!
        XCTAssertEqual(record.target, 41)
        XCTAssertTrue(record.isCompleted)
    }

    func testPastMonthsExcludeNextMonthFirstDay() {
        let firstOfDecember = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 0))!
        let records = [
            BadgeRecord(date: day(-14), count: 400, bestSet: 40),
            BadgeRecord(date: firstOfDecember, count: 900, bestSet: 40),
        ]
        let past = ChallengeEngine.pastMonths(records, goal: 50, today: day(2), calendar: calendar)
        XCTAssertEqual(past.count, 1)
        XCTAssertEqual(past[0].value, 400)
        XCTAssertFalse(past[0].isCompleted)
    }
}
