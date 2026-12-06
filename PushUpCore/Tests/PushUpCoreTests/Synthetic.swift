import Foundation
@testable import PushUpCore

/// Générateurs de données synthétiques pour les tests.
enum Synthetic {
    /// Mesures directes (sans passer par la géométrie).
    static func metrics(
        t: TimeInterval, elbow: Double, alignment: Double? = 0, tilt: Double = 15,
        knee: Double? = 175, wristBelow: Bool = true
    ) -> ProfileMetrics {
        ProfileMetrics(
            timestamp: t, side: .left, elbowAngle: elbow, alignmentDeviation: alignment,
            bodyTilt: tilt, kneeAngle: knee, wristBelowShoulder: wristBelow, normalizedShoulderHeight: 0.5
        )
    }

    /// Profil d'angle du coude pour une séance : maintien en haut, puis `reps` répétitions de
    /// `top` → `bottom` → `top`, chacune durant `repDuration` secondes. Échantillonné à `fps`.
    static func elbowTrack(
        reps: Int, top: Double = 170, bottom: Double = 75, repDuration: Double = 1.6,
        holdBefore: Double = 1.5, holdBetween: Double = 0.3, fps: Double = 30
    ) -> [(t: Double, elbow: Double)] {
        var out: [(Double, Double)] = []
        var t = 0.0
        let dt = 1 / fps
        while t < holdBefore { out.append((t, top)); t += dt }
        for _ in 0..<reps {
            let start = t
            while t < start + repDuration {
                let phase = (t - start) / repDuration // 0…1
                let value = bottom + (top - bottom) * (0.5 + 0.5 * cos(2 * .pi * phase))
                out.append((t, value))
                t += dt
            }
            let holdStart = t
            while t < holdStart + holdBetween { out.append((t, top)); t += dt }
        }
        return out
    }

    /// Construit une pose 2D de profil (personne tournée vers la gauche de l'image) avec un angle de coude donné.
    /// `hipOffset` : décalage vertical des hanches par rapport à la ligne épaule–cheville (px, + = vers le haut).
    static func profilePose(
        t: TimeInterval, elbowAngle: Double, hipOffset: Double = 0, side: BodySide = .left,
        confidence: Double = 0.9, otherSideConfidence: Double = 0.2
    ) -> PoseFrame {
        let upperArm = 140.0
        let forearm = 130.0
        let wrist = Vec2(300, 100)
        // Distance épaule–poignet selon la loi des cosinus ; l'épaule est à la verticale du poignet.
        let theta = elbowAngle * .pi / 180
        let d = (upperArm * upperArm + forearm * forearm - 2 * upperArm * forearm * cos(theta)).squareRoot()
        let shoulder = Vec2(300, 100 + d)
        // Coude : intersection des cercles (épaule, upperArm) et (poignet, forearm), côté pieds (x > 300).
        let a = (forearm * forearm - upperArm * upperArm + d * d) / (2 * d)
        let h = max(0, forearm * forearm - a * a).squareRoot()
        let elbow = Vec2(300 + h, 100 + a)

        let ankle = Vec2(1300, 110)
        let mid = shoulder + (ankle - shoulder) * 0.45
        let hip = Vec2(mid.x, mid.y + hipOffset)
        let knee = shoulder + (ankle - shoulder) * 0.72 + Vec2(0, hipOffset * 0.4)

        var keypoints: [Joint: Keypoint] = [:]
        let values: [(Joint, Vec2)] = [
            (side.shoulder, shoulder), (side.elbow, elbow), (side.wrist, wrist),
            (side.hip, hip), (side.knee, knee), (side.ankle, ankle),
        ]
        for (joint, p) in values { keypoints[joint] = Keypoint(p, confidence: confidence) }
        let other = side.opposite
        let otherValues: [(Joint, Vec2)] = [
            (other.shoulder, shoulder + Vec2(5, 0)), (other.elbow, elbow + Vec2(5, 0)), (other.wrist, wrist + Vec2(5, 0)),
            (other.hip, hip + Vec2(5, 0)), (other.knee, knee + Vec2(5, 0)), (other.ankle, ankle + Vec2(5, 0)),
        ]
        for (joint, p) in otherValues { keypoints[joint] = Keypoint(p, confidence: otherSideConfidence) }
        keypoints[.nose] = Keypoint(shoulder + Vec2(-60, 20), confidence: confidence)
        return PoseFrame(timestamp: t, imageWidth: 1920, imageHeight: 1080, keypoints: keypoints)
    }
}
