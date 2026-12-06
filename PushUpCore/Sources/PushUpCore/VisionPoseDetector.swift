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

    static let jointMapping: [VNHumanBodyPoseObservation.JointName: Joint] = [
        .nose: .nose,
        .leftShoulder: .leftShoulder, .rightShoulder: .rightShoulder,
        .leftElbow: .leftElbow, .rightElbow: .rightElbow,
        .leftWrist: .leftWrist, .rightWrist: .rightWrist,
        .leftHip: .leftHip, .rightHip: .rightHip,
        .leftKnee: .leftKnee, .rightKnee: .rightKnee,
        .leftAnkle: .leftAnkle, .rightAnkle: .rightAnkle,
    ]

    /// Réessayer en faisant pivoter l'image quand personne n'est trouvé (corps à l'horizontale).
    public var triesRotations = true
    /// Rotation qui a permis la dernière détection.
    public private(set) var currentTurn: QuarterTurn = .none
    private var nextAlternative = 0

    public init() {}

    /// - Parameter orientation: orientation réelle de l'image (vidéo filmée en portrait, par exemple).
    ///   Les rotations de secours ne sont tentées que pour une image déjà droite (`.up`).
    public func detect(
        pixelBuffer: CVPixelBuffer,
        orientation: CGImagePropertyOrientation = .up,
        timestamp: TimeInterval
    ) throws -> PoseDetectionResult {
        guard orientation == .up, triesRotations else {
            return try run(pixelBuffer, orientation: orientation, turn: .none, timestamp: timestamp)
        }
        let result = try run(pixelBuffer, orientation: .up, turn: currentTurn, timestamp: timestamp)
        if let frame = result.frame, Self.isUseful(frame) { return result }

        // Rien d'exploitable : on essaie une autre rotation (une seule par image pour garder la fluidité).
        let alternatives = QuarterTurn.allCases.filter { $0 != currentTurn }
        let turn = alternatives[nextAlternative % alternatives.count]
        nextAlternative += 1
        let alternative = try run(pixelBuffer, orientation: .up, turn: turn, timestamp: timestamp)
        if let frame = alternative.frame, Self.isUseful(frame) {
            currentTurn = turn
            return alternative
        }
        return result
    }

    private func run(
        _ pixelBuffer: CVPixelBuffer,
        orientation: CGImagePropertyOrientation,
        turn: QuarterTurn,
        timestamp: TimeInterval
    ) throws -> PoseDetectionResult {
        let visionOrientation: CGImagePropertyOrientation
        switch turn {
        case .none: visionOrientation = orientation
        case .clockwise: visionOrientation = .right
        case .counterClockwise: visionOrientation = .left
        }
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: visionOrientation, options: [:])
        try handler.perform([request])

        // Repère de sortie : image orientée selon `orientation` (sans la rotation de secours).
        var width = Double(CVPixelBufferGetWidth(pixelBuffer))
        var height = Double(CVPixelBufferGetHeight(pixelBuffer))
        switch orientation {
        case .left, .right, .leftMirrored, .rightMirrored: swap(&width, &height)
        default: break
        }

        let observations = request.results ?? []
        let frames = observations.compactMap {
            Self.frame(from: $0, turn: turn, width: width, height: height, timestamp: timestamp)
        }
        // Personne principale : celle dont le squelette occupe la plus grande surface.
        let main = frames.max { Self.extent($0) < Self.extent($1) }
        return PoseDetectionResult(frame: main, personCount: frames.count)
    }

    static func frame(
        from observation: VNHumanBodyPoseObservation, turn: QuarterTurn,
        width: Double, height: Double, timestamp: TimeInterval
    ) -> PoseFrame? {
        guard let points = try? observation.recognizedPoints(.all) else { return nil }
        var keypoints: [Joint: Keypoint] = [:]
        for (name, point) in points {
            guard let joint = jointMapping[name], point.confidence > 0 else { continue }
            let p = turn.unrotate(x: Double(point.location.x), y: Double(point.location.y))
            keypoints[joint] = Keypoint(Vec2(p.x * width, p.y * height), confidence: Double(point.confidence))
        }
        guard !keypoints.isEmpty else { return nil }
        return PoseFrame(timestamp: timestamp, imageWidth: width, imageHeight: height, keypoints: keypoints)
    }

    /// La détection est exploitable si la tête ou une épaule est repérée avec une confiance suffisante.
    static func isUseful(_ frame: PoseFrame) -> Bool {
        HeadHeightSignal.joints.contains { frame.confidence($0) >= 0.3 }
    }

    static func extent(_ frame: PoseFrame) -> Double {
        let pts = frame.keypoints.values.filter { $0.confidence >= 0.3 }.map(\.location)
        guard let minX = pts.map(\.x).min(), let maxX = pts.map(\.x).max(),
              let minY = pts.map(\.y).min(), let maxY = pts.map(\.y).max() else { return 0 }
        return (maxX - minX) * (maxY - minY)
    }
}

/// Détection de visage pour le mode « au sol ».
public final class VisionFaceDetector {
    private let request = VNDetectFaceRectanglesRequest()

    public init() {}

    /// Taille du plus grand visage : côté le plus long de sa boîte, en fraction du plus petit côté de l'image
    /// (indépendant de l'orientation du téléphone). nil si aucun visage.
    public func largestFaceSize(pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation = .up) throws -> Double? {
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation, options: [:])
        try handler.perform([request])
        let width = Double(CVPixelBufferGetWidth(pixelBuffer))
        let height = Double(CVPixelBufferGetHeight(pixelBuffer))
        let shortSide = min(width, height)
        guard shortSide > 0 else { return nil }
        return (request.results ?? []).map { face in
            max(Double(face.boundingBox.width) * width, Double(face.boundingBox.height) * height) / shortSide
        }.max()
    }
}
#endif
