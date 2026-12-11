import XCTest
@testable import PushUpCore

final class QuarterTurnTests: XCTestCase {
    func testRoundTrip() {
        for turn in QuarterTurn.allCases {
            for (x, y) in [(0.1, 0.2), (0.9, 0.3), (0.5, 0.5), (0, 1)] {
                let r = turn.rotate(x: x, y: y)
                let back = turn.unrotate(x: r.x, y: r.y)
                XCTAssertEqual(back.x, x, accuracy: 1e-12)
                XCTAssertEqual(back.y, y, accuracy: 1e-12)
            }
        }
    }

    func testClockwiseMovesTopRightToBottomRight() {
        let r = QuarterTurn.clockwise.rotate(x: 1, y: 1)
        XCTAssertEqual(r.x, 1)
        XCTAssertEqual(r.y, 0)
    }

    func testCounterClockwiseMovesTopRightToTopLeft() {
        let r = QuarterTurn.counterClockwise.rotate(x: 1, y: 1)
        XCTAssertEqual(r.x, 0)
        XCTAssertEqual(r.y, 1)
    }
}

final class MotionRepCounterTests: XCTestCase {
    /// Hauteur de tête : maintien en haut, puis `reps` oscillations de `amplitude` px (image de 1000 px de haut).
    func testFirstRepStartsWhenGoingDown() {
        // 6 s immobile en haut (on se prépare), puis 3 pompes de 1,4 s.
        var counter = MotionRepCounter()
        var durations: [Double] = []
        for p in headTrack(reps: 3, holdBefore: 6, noise: 2) where counter.process(p.y, referenceLength: 1000, at: p.t) {
            durations.append(counter.lastRep?.duration ?? 0)
        }
        XCTAssertEqual(durations.count, 3)
        XCTAssertLessThan(durations[0], 1.6)
        XCTAssertLessThan(abs(durations[0] - durations[1]), 0.4)
    }

    func testPreparationPositionDoesNotInflateAmplitude() {
        // 2 s un peu plus haut (on se met en place), 4 s en planche, puis 3 pompes de 150 px.
        var counter = MotionRepCounter()
        var track = (0..<60).map { (t: Double($0) / 30, y: 530.0) }
        track += headTrack(reps: 3, holdBefore: 4).map { (t: $0.t + 2, y: $0.y) }
        var amplitudes: [Double] = []
        for p in track where counter.process(p.y, referenceLength: 1000, at: p.t) {
            amplitudes.append(counter.lastRep?.amplitude ?? 0)
        }
        XCTAssertEqual(amplitudes.count, 3)
        XCTAssertEqual(amplitudes[0], 150, accuracy: 10)
    }

    func testLyingDownDuringRestIsNotARep() {
        // En haut, on s'allonge 10 s (repos), on remonte en planche, puis 3 vraies pompes.
        var track: [(t: Double, y: Double)] = []
        var t = 0.0
        func hold(_ y: Double, _ seconds: Double) { let end = t + seconds; while t < end { track.append((t, y)); t += 1.0 / 30 } }
        func ramp(_ from: Double, _ to: Double, _ seconds: Double) {
            let start = t
            while t < start + seconds { track.append((t, from + (to - from) * (t - start) / seconds)); t += 1.0 / 30 }
        }
        hold(500, 1); ramp(500, 300, 1); hold(300, 10); ramp(300, 500, 1)
        track += headTrack(reps: 3, holdBefore: 1).map { (t: $0.t + t, y: $0.y) }
        var counter = MotionRepCounter()
        var durations: [Double] = []
        for p in track where counter.process(p.y, referenceLength: 1000, at: p.t) {
            durations.append(counter.lastRep?.duration ?? 0)
        }
        XCTAssertEqual(durations.count, 3)
        XCTAssertTrue(durations.allSatisfy { $0 < 2 })
    }

    private func headTrack(
        reps: Int, amplitude: Double = 150, base: Double = 500, repDuration: Double = 1.4,
        holdBefore: Double = 1.0, amplitudeEnd: Double? = nil, noise: Double = 0, fps: Double = 30
    ) -> [(t: Double, y: Double)] {
        var rng = SeededGenerator(seed: 7)
        var out: [(t: Double, y: Double)] = []
        var t = 0.0
        let dt = 1 / fps
        func jitter() -> Double { noise > 0 ? Double.random(in: -noise...noise, using: &rng) : 0 }
        while t < holdBefore {
            out.append((t, base + jitter()))
            t += dt
        }
        for i in 0..<reps {
            var a = amplitude
            if let end = amplitudeEnd { a = amplitude + (end - amplitude) * Double(i) / Double(max(1, reps - 1)) }
            let start = t
            while t < start + repDuration {
                let phase = (t - start) / repDuration
                out.append((t, base - a * (0.5 - 0.5 * cos(2 * .pi * phase)) + jitter()))
                t += dt
            }
        }
        let end = t
        while t < end + 1 {
            out.append((t, base + jitter()))
            t += dt
        }
        return out
    }

    private func count(_ track: [(t: Double, y: Double?)]) -> Int {
        var counter = MotionRepCounter()
        for s in track { _ = counter.process(s.y, referenceLength: 1000, at: s.t) }
        return counter.count
    }

    private func count(_ track: [(t: Double, y: Double)]) -> Int {
        count(track.map { (t: $0.t, y: Optional($0.y)) })
    }

    func testCountsReps() {
        XCTAssertEqual(count(headTrack(reps: 10)), 10)
    }

    func testCountsNoisyReps() {
        XCTAssertEqual(count(headTrack(reps: 12, noise: 6)), 12)
    }

    func testIgnoresSmallMovements() {
        XCTAssertEqual(count(headTrack(reps: 10, amplitude: 25, noise: 4)), 0)
    }

    func testCountsWhenAmplitudeDecreasesWithFatigue() {
        XCTAssertEqual(count(headTrack(reps: 15, amplitude: 180, amplitudeEnd: 90)), 15)
    }

    func testFastReps() {
        XCTAssertEqual(count(headTrack(reps: 10, repDuration: 0.7)), 10)
    }

    func testGettingIntoPositionAndStandingUpDoNotCount() {
        // Debout (tête à 900), descente en position (500), 5 pompes, puis on se relève.
        var track: [(t: Double, y: Double)] = []
        var t = 0.0
        let dt = 1 / 30.0
        while t < 1 { track.append((t, 900)); t += dt }
        let downStart = t
        while t < downStart + 1.5 { track.append((t, 900 - 400 * (t - downStart) / 1.5)); t += dt }
        let offset = t
        for s in headTrack(reps: 5) { track.append((offset + s.t, s.y)) }
        t = track.last!.t + dt
        let upStart = t
        while t < upStart + 1.5 { track.append((t, 500 + 400 * (t - upStart) / 1.5)); t += dt }
        while t < upStart + 3 { track.append((t, 900)); t += dt }
        XCTAssertEqual(count(track), 5)
    }

    func testBriefLossKeepsCounting() {
        let track = headTrack(reps: 6).map { s -> (t: Double, y: Double?) in
            (s.t, (s.t > 3.0 && s.t < 3.4) ? nil : s.y)
        }
        XCTAssertEqual(count(track), 6)
    }

    func testLongLossThenResumeAccumulates() {
        var track: [(t: Double, y: Double?)] = headTrack(reps: 3).map { ($0.t, Optional($0.y)) }
        let end = track.last!.t
        for i in 1...120 { track.append((end + Double(i) / 30, nil)) }
        let offset = end + 4.1
        track += headTrack(reps: 4, base: 600).map { (offset + $0.t, Optional($0.y)) }
        XCTAssertEqual(count(track), 7)
    }

    func testPipelineWithSyntheticPose() {
        var pipeline = SimplePushUpPipeline()
        for s in Synthetic.elbowTrack(reps: 8) {
            _ = pipeline.process(Synthetic.profilePose(t: s.t, elbowAngle: s.elbow), at: s.t)
        }
        XCTAssertEqual(pipeline.counter.count, 8)
    }

    func testHeadSignalSurvivesMissingNose() throws {
        var signal = HeadHeightSignal()
        let full = Synthetic.profilePose(t: 0, elbowAngle: 170, otherSideConfidence: 0.9)
        let a = try XCTUnwrap(signal.value(for: full))
        var partial = full
        partial.keypoints[.nose] = nil
        let b = try XCTUnwrap(signal.value(for: partial))
        XCTAssertEqual(a, b, accuracy: 1e-9)
    }
}

final class FloorPipelineTests: XCTestCase {
    /// Distance tête–écran (cm) : 60 en haut, 12 en bas ; visage perdu sous `lostBelow` cm.
    private func run(reps: Int, top: Double = 60, bottom: Double = 12, repDuration: Double = 1.5, lostBelow: Double = 0) -> Int {
        var pipeline = FloorPushUpPipeline()
        var t = 0.0
        let dt = 1 / 30.0
        func feed(_ distance: Double) {
            // Un visage d'environ 15 cm de haut, champ de la caméra ~ 70° : taille ≈ 10 / distance.
            let size = min(1.5, 10 / distance)
            _ = pipeline.process(faceSize: distance < lostBelow ? nil : size, at: t)
            t += dt
        }
        while t < 1 { feed(top) }
        for _ in 0..<reps {
            let start = t
            while t < start + repDuration {
                let phase = (t - start) / repDuration
                feed(top - (top - bottom) * (0.5 - 0.5 * cos(2 * .pi * phase)))
            }
        }
        let end = t
        while t < end + 1 { feed(top) }
        return pipeline.counter.count
    }

    func testCountsReps() {
        XCTAssertEqual(run(reps: 10), 10)
    }

    func testCountsWhenFaceIsLostAtTheBottom() {
        XCTAssertEqual(run(reps: 10, lostBelow: 20), 10)
    }

    func testIgnoresSmallHeadMovements() {
        XCTAssertEqual(run(reps: 10, top: 60, bottom: 57), 0)
    }

    func testDistanceProxyIsInverselyProportional() {
        XCTAssertEqual(FloorPushUpPipeline.distanceProxy(faceSize: 0.2) * 2, FloorPushUpPipeline.distanceProxy(faceSize: 0.1), accuracy: 1e-9)
    }
}

final class OrientationTests: XCTestCase {
    func testAlignedIsIdentityForUp() {
        let f = Synthetic.profilePose(t: 0, elbowAngle: 120)
        let a = f.aligned(up: Vec2(0, 1))
        XCTAssertEqual(a.keypoints[.leftShoulder]?.location, f.keypoints[.leftShoulder]?.location)
    }

    func testAlignedRestoresSidewaysPose() throws {
        // Pose tournée de 90° (le haut de la scène pointe vers +x dans l'image) : après redressement,
        // l'analyse doit retrouver un corps horizontal et le bon angle du coude.
        let original = Synthetic.profilePose(t: 0, elbowAngle: 120)
        var sideways = original
        let c = Vec2(original.imageWidth / 2, original.imageHeight / 2)
        for (j, kp) in original.keypoints {
            let d = kp.location - c
            sideways.keypoints[j] = Keypoint(c + Vec2(d.y, -d.x), confidence: kp.confidence) // rotation de −90°
        }
        var analyzer = ProfileAnalyzer()
        let raw = try XCTUnwrap(analyzer.analyze(sideways))
        XCTAssertFalse(analyzer.isHorizontal(raw))
        analyzer.reset()
        let fixed = try XCTUnwrap(analyzer.analyze(sideways.aligned(up: Vec2(1, 0))))
        XCTAssertTrue(analyzer.isHorizontal(fixed))
        XCTAssertEqual(fixed.elbowAngle, 120, accuracy: 0.5)
        XCTAssertTrue(fixed.wristBelowShoulder)
    }

    func testImageUpPortraitUpright() throws {
        // Portrait, iPhone debout : gravité vers le bas de l'appareil (−y), rotation 90°.
        let up = try XCTUnwrap(GravityMapping.imageUp(gravityX: 0, gravityY: -1, gravityZ: 0, rotationAngle: 90, mirrored: false))
        XCTAssertEqual(up.x, 0, accuracy: 1e-9)
        XCTAssertEqual(up.y, 1, accuracy: 1e-9)
    }

    func testImageUpLandscapeWithMatchingRotation() throws {
        // Paysage (haut de l'iPhone vers la gauche) : gravité vers −x de l'appareil, rotation 0°.
        let up = try XCTUnwrap(GravityMapping.imageUp(gravityX: -1, gravityY: 0, gravityZ: 0, rotationAngle: 0, mirrored: false))
        XCTAssertEqual(up.x, 0, accuracy: 1e-9)
        XCTAssertEqual(up.y, 1, accuracy: 1e-9)
    }

    func testImageUpLandscapeWithWrongRotation() throws {
        // Paysage mais image restée en rotation portrait : le haut de la scène est sur le côté de l'image.
        let up = try XCTUnwrap(GravityMapping.imageUp(gravityX: -1, gravityY: 0, gravityZ: 0, rotationAngle: 90, mirrored: false))
        XCTAssertEqual(abs(up.x), 1, accuracy: 1e-9)
        XCTAssertEqual(up.y, 0, accuracy: 1e-9)
    }

    func testFlatPhoneHasNoUp() {
        XCTAssertNil(GravityMapping.imageUp(gravityX: 0.05, gravityY: 0.05, gravityZ: -1, rotationAngle: 90, mirrored: false))
    }
}
