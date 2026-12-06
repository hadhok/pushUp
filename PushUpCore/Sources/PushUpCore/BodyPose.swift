import Foundation

/// Points du corps utilisés par l'algorithme (sous-ensemble de ceux fournis par Vision).
public enum Joint: String, CaseIterable, Sendable, Codable {
    case nose
    case leftShoulder, rightShoulder
    case leftElbow, rightElbow
    case leftWrist, rightWrist
    case leftHip, rightHip
    case leftKnee, rightKnee
    case leftAnkle, rightAnkle
}

public enum BodySide: String, Sendable, Codable, CaseIterable {
    case left, right

    public var shoulder: Joint { self == .left ? .leftShoulder : .rightShoulder }
    public var elbow: Joint { self == .left ? .leftElbow : .rightElbow }
    public var wrist: Joint { self == .left ? .leftWrist : .rightWrist }
    public var hip: Joint { self == .left ? .leftHip : .rightHip }
    public var knee: Joint { self == .left ? .leftKnee : .rightKnee }
    public var ankle: Joint { self == .left ? .leftAnkle : .rightAnkle }

    public var joints: [Joint] { [shoulder, elbow, wrist, hip, knee, ankle] }
    public var opposite: BodySide { self == .left ? .right : .left }
}

public struct Keypoint: Sendable, Equatable {
    public var location: Vec2
    public var confidence: Double

    public init(_ location: Vec2, confidence: Double) {
        self.location = location
        self.confidence = confidence
    }
}

/// Une image analysée : positions des points du corps en pixels (origine en bas à gauche, y vers le haut).
public struct PoseFrame: Sendable {
    public var timestamp: TimeInterval
    /// Taille de l'image (orientée) en pixels.
    public var imageWidth: Double
    public var imageHeight: Double
    public var keypoints: [Joint: Keypoint]

    public init(timestamp: TimeInterval, imageWidth: Double, imageHeight: Double, keypoints: [Joint: Keypoint]) {
        self.timestamp = timestamp
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.keypoints = keypoints
    }

    public func point(_ joint: Joint, minConfidence: Double) -> Vec2? {
        guard let kp = keypoints[joint], kp.confidence >= minConfidence else { return nil }
        return kp.location
    }

    public func confidence(_ joint: Joint) -> Double { keypoints[joint]?.confidence ?? 0 }
}
