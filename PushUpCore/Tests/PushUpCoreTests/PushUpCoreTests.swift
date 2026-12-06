import XCTest
@testable import PushUpCore

final class GeometryTests: XCTestCase {
    func testRightAngle() throws {
        let angle = try XCTUnwrap(Geometry.angle(Vec2(1, 0), vertex: Vec2(0, 0), Vec2(0, 1)))
        XCTAssertEqual(angle, 90, accuracy: 1e-9)
    }

    func testStraightAngle() throws {
        let angle = try XCTUnwrap(Geometry.angle(Vec2(-1, 0), vertex: Vec2(0, 0), Vec2(2, 0)))
        XCTAssertEqual(angle, 180, accuracy: 1e-9)
    }

    func testDegenerateAngle() {
        XCTAssertNil(Geometry.angle(Vec2(0, 0), vertex: Vec2(0, 0), Vec2(1, 1)))
    }

    func testTilt() {
        XCTAssertEqual(Geometry.tiltFromHorizontal(Vec2(0, 0), Vec2(10, 0)), 0, accuracy: 1e-9)
        XCTAssertEqual(Geometry.tiltFromHorizontal(Vec2(0, 0), Vec2(-10, 10)), 45, accuracy: 1e-9)
        XCTAssertEqual(Geometry.tiltFromHorizontal(Vec2(0, 0), Vec2(0, 10)), 90, accuracy: 1e-9)
    }

    func testSignedOffset() {
        XCTAssertGreaterThan(Geometry.signedVerticalOffset(of: Vec2(5, 3), fromLine: Vec2(0, 0), Vec2(10, 0)), 0)
        XCTAssertLessThan(Geometry.signedVerticalOffset(of: Vec2(5, -3), fromLine: Vec2(10, 0), Vec2(0, 0)), 0)
    }
}

final class OneEuroFilterTests: XCTestCase {
    func testConstantSignalIsUnchanged() {
        var f = OneEuroFilter()
        for i in 0..<30 {
            XCTAssertEqual(f.filter(42, at: Double(i) / 30), 42, accuracy: 1e-9)
        }
    }

    func testConvergesToStep() {
        var f = OneEuroFilter(minCutoff: 1.2, beta: 0.01)
        _ = f.filter(0, at: 0)
        var last = 0.0
        for i in 1...60 { last = f.filter(100, at: Double(i) / 30) }
        XCTAssertEqual(last, 100, accuracy: 1)
    }

    func testSmootherReducesJitter() {
        var smoother = PoseSmoother()
        var maxDelta = 0.0
        var previous: Double?
        for i in 0..<90 {
            let jitter = (i % 2 == 0) ? 4.0 : -4.0
            let frame = PoseFrame(
                timestamp: Double(i) / 30, imageWidth: 100, imageHeight: 100,
                keypoints: [.nose: Keypoint(Vec2(50 + jitter, 50), confidence: 1)]
            )
            let x = smoother.smooth(frame).keypoints[.nose]!.location.x
            if i > 30, let p = previous { maxDelta = max(maxDelta, abs(x - p)) }
            previous = x
        }
        XCTAssertLessThan(maxDelta, 4) // brut : 8 px d'une image à l'autre
    }
}

final class ProfileAnalyzerTests: XCTestCase {
    func testElbowAngleFromPose() throws {
        var analyzer = ProfileAnalyzer()
        for expected in [70.0, 90, 120, 160, 175] {
            let m = try XCTUnwrap(analyzer.analyze(Synthetic.profilePose(t: 0, elbowAngle: expected)))
            XCTAssertEqual(m.elbowAngle, expected, accuracy: 0.5)
        }
    }

    func testStraightBodyIsAligned() throws {
        var analyzer = ProfileAnalyzer()
        let m = try XCTUnwrap(analyzer.analyze(Synthetic.profilePose(t: 0, elbowAngle: 170)))
        XCTAssertEqual(try XCTUnwrap(m.alignmentDeviation), 0, accuracy: 0.5)
        XCTAssertTrue(analyzer.isHorizontal(m))
        XCTAssertTrue(m.wristBelowShoulder)
    }

    func testPikeAndSagSigns() throws {
        var analyzer = ProfileAnalyzer()
        let pike = try XCTUnwrap(analyzer.analyze(Synthetic.profilePose(t: 0, elbowAngle: 170, hipOffset: 150)))
        XCTAssertGreaterThan(try XCTUnwrap(pike.alignmentDeviation), 20)
        let sag = try XCTUnwrap(analyzer.analyze(Synthetic.profilePose(t: 0, elbowAngle: 170, hipOffset: -150)))
        XCTAssertLessThan(try XCTUnwrap(sag.alignmentDeviation), -20)
    }

    func testChoosesMostVisibleSide() throws {
        var analyzer = ProfileAnalyzer()
        let m = try XCTUnwrap(analyzer.analyze(Synthetic.profilePose(t: 0, elbowAngle: 170, side: .right)))
        XCTAssertEqual(m.side, .right)
    }

    func testSideSwitchNeedsSeveralFrames() throws {
        var analyzer = ProfileAnalyzer()
        _ = analyzer.analyze(Synthetic.profilePose(t: 0, elbowAngle: 170, side: .left))
        XCTAssertEqual(analyzer.currentSide, .left)
        _ = analyzer.analyze(Synthetic.profilePose(t: 0.03, elbowAngle: 170, side: .right))
        XCTAssertEqual(analyzer.currentSide, .left)
        for i in 0..<12 {
            _ = analyzer.analyze(Synthetic.profilePose(t: 0.06 + Double(i) * 0.03, elbowAngle: 170, side: .right))
        }
        XCTAssertEqual(analyzer.currentSide, .right)
    }

    func testMissingJointsReturnNil() {
        var analyzer = ProfileAnalyzer()
        var frame = Synthetic.profilePose(t: 0, elbowAngle: 170)
        for side in BodySide.allCases { frame.keypoints[side.elbow] = nil }
        XCTAssertNil(analyzer.analyze(frame))
    }

    func testStandingPersonIsNotHorizontal() throws {
        var analyzer = ProfileAnalyzer()
        let keypoints: [Joint: Keypoint] = [
            .leftShoulder: Keypoint(Vec2(500, 900), confidence: 0.9),
            .leftElbow: Keypoint(Vec2(500, 750), confidence: 0.9),
            .leftWrist: Keypoint(Vec2(520, 600), confidence: 0.9),
            .leftHip: Keypoint(Vec2(500, 550), confidence: 0.9),
            .leftKnee: Keypoint(Vec2(500, 300), confidence: 0.9),
            .leftAnkle: Keypoint(Vec2(500, 50), confidence: 0.9),
        ]
        let m = try XCTUnwrap(analyzer.analyze(PoseFrame(timestamp: 0, imageWidth: 1080, imageHeight: 1920, keypoints: keypoints)))
        XCTAssertFalse(analyzer.isHorizontal(m))
    }
}

final class RepCounterTests: XCTestCase {
    /// Rejoue une piste d'angles avec des mesures par ailleurs parfaites (sauf `modify`).
    private func run(
        _ track: [(t: Double, elbow: Double)],
        strictness: Strictness = .standard,
        modify: (Double, inout ProfileMetrics) -> Void = { _, _ in }
    ) -> (counter: RepCounter, events: [RepCounterEvent]) {
        var counter = RepCounter(config: .init(strictness: strictness))
        var events: [RepCounterEvent] = []
        for sample in track {
            var m = Synthetic.metrics(t: sample.t, elbow: sample.elbow)
            modify(sample.t, &m)
            events += counter.process(m, isHorizontal: m.bodyTilt <= 35, at: sample.t)
        }
        return (counter, events)
    }

    func testCountsCleanReps() {
        let (counter, events) = run(Synthetic.elbowTrack(reps: 10))
        XCTAssertEqual(events.first, .ready)
        XCTAssertEqual(counter.validCount, 10)
        XCTAssertEqual(counter.rejectedCount, 0)
        XCTAssertTrue(counter.reps.allSatisfy { $0.formScore >= 95 })
    }

    func testLockoutCalibratedWhenArmsReadBelowThreshold() {
        // Vision mesure souvent 145–150° pour un bras tendu : le verrouillage se calibre sur la personne.
        let (counter, events) = run(Synthetic.elbowTrack(reps: 6, top: 148, bottom: 75))
        XCTAssertEqual(events.first, .ready)
        XCTAssertEqual(counter.upAngle, 140, accuracy: 1e-9)
        XCTAssertEqual(counter.validCount, 6)
    }

    func testCalibrationNeverExceedsStrictnessThreshold() {
        let (counter, _) = run(Synthetic.elbowTrack(reps: 2, top: 178))
        XCTAssertEqual(counter.upAngle, Strictness.standard.thresholds.upAngle)
    }

    func testBentArmsDoNotStart() {
        let (counter, events) = run(Synthetic.elbowTrack(reps: 4, top: 125, bottom: 70))
        XCTAssertTrue(events.isEmpty)
        XCTAssertEqual(counter.validCount, 0)
    }

    func testNoCountBeforeReady() {
        // Répétitions qui commencent sans maintien de la position haute : la première ne compte pas
        // tant que la position n'a pas été tenue 1 s.
        let (counter, _) = run(Synthetic.elbowTrack(reps: 3, holdBefore: 0, holdBetween: 0))
        XCTAssertLessThan(counter.validCount, 3)
    }

    func testRejectsPartialDepth() {
        let (counter, _) = run(Synthetic.elbowTrack(reps: 5, bottom: 115))
        XCTAssertEqual(counter.validCount, 0)
        XCTAssertEqual(counter.rejectedCount, 5)
        XCTAssertTrue(counter.reps.allSatisfy { $0.rejectionFaults == [.partialDepth] })
    }

    func testLenientAcceptsShallowerReps() {
        let (counter, _) = run(Synthetic.elbowTrack(reps: 5, bottom: 100), strictness: .lenient)
        XCTAssertEqual(counter.validCount, 5)
        let (strict, _) = run(Synthetic.elbowTrack(reps: 5, bottom: 100), strictness: .strict)
        XCTAssertEqual(strict.validCount, 0)
    }

    func testSmallJitterIsIgnored() {
        var track: [(t: Double, elbow: Double)] = []
        for i in 0..<300 {
            let t = Double(i) / 30
            track.append((t, 165 + 8 * sin(t * 7)))
        }
        let (counter, _) = run(track)
        XCTAssertEqual(counter.validCount + counter.rejectedCount, 0)
    }

    func testRejectsSaggingHips() {
        let (counter, _) = run(Synthetic.elbowTrack(reps: 4)) { _, m in m.alignmentDeviation = -30 }
        XCTAssertEqual(counter.validCount, 0)
        XCTAssertEqual(counter.rejectedCount, 4)
        XCTAssertTrue(counter.reps.allSatisfy { $0.rejectionFaults.contains(.hipsSagging) })
    }

    func testRejectsHipsTooHigh() {
        let (counter, _) = run(Synthetic.elbowTrack(reps: 3)) { _, m in m.alignmentDeviation = 28 }
        XCTAssertEqual(counter.validCount, 0)
        XCTAssertTrue(counter.reps.allSatisfy { $0.rejectionFaults.contains(.hipsTooHigh) })
    }

    func testRejectsKneesOnGround() {
        let (counter, _) = run(Synthetic.elbowTrack(reps: 3)) { _, m in m.kneeAngle = 95 }
        XCTAssertEqual(counter.validCount, 0)
        XCTAssertTrue(counter.reps.allSatisfy { $0.rejectionFaults.contains(.kneesOnGround) })
    }

    func testRejectsIncompleteLockout() {
        // Planche 1,5 s, puis : descente à 80, remontée à 130 seulement, redescente à 80, remontée complète.
        var track: [(t: Double, elbow: Double)] = []
        var t = 0.0
        func segment(from a: Double, to b: Double, duration: Double) {
            let steps = Int(duration * 30)
            for i in 0..<steps {
                track.append((t, a + (b - a) * Double(i) / Double(steps)))
                t += 1.0 / 30
            }
        }
        segment(from: 170, to: 170, duration: 1.5)
        segment(from: 170, to: 80, duration: 0.8)
        segment(from: 80, to: 130, duration: 0.5)
        segment(from: 130, to: 80, duration: 0.5)
        segment(from: 80, to: 170, duration: 0.8)
        segment(from: 170, to: 170, duration: 0.5)
        let (counter, _) = run(track)
        XCTAssertEqual(counter.rejectedCount, 1)
        XCTAssertEqual(counter.reps.first?.rejectionFaults, [.incompleteLockout])
        XCTAssertEqual(counter.validCount, 1)
    }

    func testFastRepGetsWarningButCounts() {
        let (counter, _) = run(Synthetic.elbowTrack(reps: 3, repDuration: 1.0))
        XCTAssertEqual(counter.validCount, 3)
        XCTAssertTrue(counter.reps.allSatisfy { $0.warnings.contains(.tooFast) })
    }

    func testStandingPersonNeverCounts() {
        // Flexions des bras debout (corps vertical) : ni « prêt », ni pompe.
        let (counter, events) = run(Synthetic.elbowTrack(reps: 5)) { _, m in m.bodyTilt = 85 }
        XCTAssertTrue(events.isEmpty)
        XCTAssertEqual(counter.validCount, 0)
    }

    func testLostTrackingPausesAndResumes() {
        var counter = RepCounter()
        var events: [RepCounterEvent] = []
        let track = Synthetic.elbowTrack(reps: 2)
        for s in track { events += counter.process(Synthetic.metrics(t: s.t, elbow: s.elbow), isHorizontal: true, at: s.t) }
        let end = track.last!.t
        // Personne invisible pendant 3 s.
        for i in 1...90 { events += counter.process(nil, isHorizontal: false, at: end + Double(i) / 30) }
        XCTAssertEqual(events.last, .paused(.lostTracking))
        XCTAssertEqual(counter.phase, .waiting)
        // Reprise : 2 nouvelles pompes, le compteur continue.
        let offset = end + 3.1
        for s in Synthetic.elbowTrack(reps: 2) {
            events += counter.process(Synthetic.metrics(t: offset + s.t, elbow: s.elbow), isHorizontal: true, at: offset + s.t)
        }
        XCTAssertEqual(counter.validCount, 4)
    }

    func testBriefOcclusionDoesNotPause() {
        var counter = RepCounter()
        var events: [RepCounterEvent] = []
        for s in Synthetic.elbowTrack(reps: 3) {
            // 0,5 s sans détection au milieu de la 2e pompe.
            let hidden = s.t > 3.5 && s.t < 4.0
            events += counter.process(hidden ? nil : Synthetic.metrics(t: s.t, elbow: s.elbow), isHorizontal: !hidden, at: s.t)
        }
        XCTAssertFalse(events.contains(.paused(.lostTracking)))
        XCTAssertEqual(counter.validCount, 3)
    }
}

final class PipelineTests: XCTestCase {
    func testEndToEndWithSyntheticPoses() {
        var pipeline = PushUpPipeline()
        for s in Synthetic.elbowTrack(reps: 8) {
            _ = pipeline.process(Synthetic.profilePose(t: s.t, elbowAngle: s.elbow), at: s.t)
        }
        XCTAssertEqual(pipeline.counter.validCount, 8)
        XCTAssertEqual(pipeline.counter.rejectedCount, 0)
    }

    func testEndToEndWithNoise() {
        var pipeline = PushUpPipeline()
        var rng = SeededGenerator(seed: 42)
        for s in Synthetic.elbowTrack(reps: 8) {
            var pose = Synthetic.profilePose(t: s.t, elbowAngle: s.elbow)
            for (joint, kp) in pose.keypoints {
                let noise = Vec2(Double.random(in: -6...6, using: &rng), Double.random(in: -6...6, using: &rng))
                pose.keypoints[joint] = Keypoint(kp.location + noise, confidence: kp.confidence)
            }
            _ = pipeline.process(pose, at: s.t)
        }
        XCTAssertEqual(pipeline.counter.validCount, 8)
    }

    func testStrictnessCanBeChanged() {
        var pipeline = PushUpPipeline(strictness: .lenient)
        XCTAssertEqual(pipeline.strictness, .lenient)
        pipeline.strictness = .strict
        XCTAssertEqual(pipeline.counter.config.thresholds, Strictness.strict.thresholds)
    }
}

/// Générateur pseudo-aléatoire déterministe (SplitMix64) pour des tests reproductibles.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
