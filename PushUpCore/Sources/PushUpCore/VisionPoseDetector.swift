#if canImport(Vision)
import CoreVideo
import Foundation
import ImageIO
import Vision

/// Résultat de la détection sur une image.
public struct PoseDetectionResult: Sendable {
    /// Pose de la personne principale, nil si personne n'est détecté.
    public var frame: PoseFrame?
    /// Nombre de personnes détectées (> 1 : message « Une seule personne dans le champ »).
    public var personCount: Int
}

/// Enveloppe `VNDetectHumanBodyPoseRequest` et convertit le résultat en `PoseFrame`
/// (coordonnées en pixels de l'image orientée, origine en bas à gauche).
/// Pas thread-safe : à utiliser depuis une seule file.
public final class VisionPoseDetector {
    private let request = VNDetectHumanBodyPoseRequest()

    nonisolated(unsafe) static let jointMapping: [VNHumanBodyPoseObservation.JointName: Joint] = [
        .nose: .nose,
        .leftShoulder: .leftShoulder, .rightShoulder: .rightShoulder,
        .leftElbow: .leftElbow, .rightElbow: .rightElbow,
        .leftWrist: .leftWrist, .rightWrist: .rightWrist,
        .leftHip: .leftHip, .rightHip: .rightHip,
        .leftKnee: .leftKnee, .rightKnee: .rightKnee,
        .leftAnkle: .leftAnkle, .rightAnkle: .rightAnkle,
    ]

    public init() {}

    public func detect(
        pixelBuffer: CVPixelBuffer,
        orientation: CGImagePropertyOrientation = .up,
        timestamp: TimeInterval
    ) throws -> PoseDetectionResult {
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation, options: [:])
        try handler.perform([request])

        var width = Double(CVPixelBufferGetWidth(pixelBuffer))
        var height = Double(CVPixelBufferGetHeight(pixelBuffer))
        switch orientation {
        case .left, .right, .leftMirrored, .rightMirrored: swap(&width, &height)
        default: break
        }

        let observations = request.results ?? []
        let frames = observations.compactMap { Self.frame(from: $0, width: width, height: height, timestamp: timestamp) }
        // Personne principale : celle dont le squelette occupe la plus grande surface.
        let main = frames.max { Self.extent($0) < Self.extent($1) }
        return PoseDetectionResult(frame: main, personCount: frames.count)
    }

    static func frame(from observation: VNHumanBodyPoseObservation, width: Double, height: Double, timestamp: TimeInterval) -> PoseFrame? {
        guard let points = try? observation.recognizedPoints(.all) else { return nil }
        var keypoints: [Joint: Keypoint] = [:]
        for (name, point) in points {
            guard let joint = jointMapping[name], point.confidence > 0 else { continue }
            keypoints[joint] = Keypoint(
                Vec2(Double(point.location.x) * width, Double(point.location.y) * height),
                confidence: Double(point.confidence)
            )
        }
        guard !keypoints.isEmpty else { return nil }
        return PoseFrame(timestamp: timestamp, imageWidth: width, imageHeight: height, keypoints: keypoints)
    }

    static func extent(_ frame: PoseFrame) -> Double {
        let pts = frame.keypoints.values.filter { $0.confidence >= 0.3 }.map(\.location)
        guard let minX = pts.map(\.x).min(), let maxX = pts.map(\.x).max(),
              let minY = pts.map(\.y).min(), let maxY = pts.map(\.y).max() else { return 0 }
        return (maxX - minX) * (maxY - minY)
    }
}
#endif
