import XCTest
@testable import PushUpCore

/// Mode « bien faites » filmé de face : on le dit clairement au lieu de « corps pas horizontal ».
final class FacingCameraTests: XCTestCase {
    private func output(tilt: Double, widthRatio: Double?) -> PipelineOutput {
        let m = ProfileMetrics(
            timestamp: 0, side: .left, elbowAngle: 178, alignmentDeviation: nil, bodyTilt: tilt,
            kneeAngle: nil, wristBelowShoulder: true, normalizedShoulderHeight: 0.9, shoulderWidthRatio: widthRatio
        )
        return PipelineOutput(
            timestamp: 0, pose: nil, metrics: m, isHorizontal: tilt <= 35, events: [], phase: .waiting,
            validCount: 0, rejectedCount: 0, depthProgress: 0
        )
    }

    func testFrontViewIsExplained() {
        let out = output(tilt: 74, widthRatio: 1.1)
        XCTAssertEqual(SessionStatus.from(out, personCount: 1), .facingCamera)
        let check = FormCheck.checklist(out).first { $0.id == "horizontal" }
        XCTAssertEqual(check?.label, "De profil : l'iPhone sur le côté")
        XCTAssertEqual(check?.ok, false)
    }

    func testProfileViewKeepsTiltCheck() {
        let out = output(tilt: 74, widthRatio: 0.2)
        XCTAssertEqual(SessionStatus.from(out, personCount: 1), .notInPosition)
        XCTAssertEqual(FormCheck.checklist(out).first { $0.id == "horizontal" }?.label, "Corps à l'horizontale")
    }

    func testHorizontalBodyIsNeverFlaggedAsFrontal() {
        let out = output(tilt: 10, widthRatio: 1.1)
        XCTAssertEqual(FormCheck.checklist(out).first { $0.id == "horizontal" }?.ok, true)
    }
}
