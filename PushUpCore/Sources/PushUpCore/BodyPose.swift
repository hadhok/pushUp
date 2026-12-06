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

extension PoseFrame {
    /// Copie dont les points sont tournés (autour du centre de l'image) pour que la direction `up`
    /// (vecteur dans le repère de l'image, opposé à la gravité) devienne le haut (+y).
    /// Rend l'analyse indépendante de l'orientation de l'iPhone (portrait, paysage, incliné).
    public func aligned(up: Vec2) -> PoseFrame {
        let length = up.length
        guard length > 1e-6 else { return self }
        let ux = up.x / length
        let uy = up.y / length
        // Rotation qui envoie (ux, uy) sur (0, 1) : angle = atan2(ux, uy).
        if abs(ux) < 1e-3 && uy > 0 { return self }
        let cosA = uy
        let sinA = ux
        let center = Vec2(imageWidth / 2, imageHeight / 2)
        var out = self
        for (joint, kp) in keypoints {
            let d = kp.location - center
            let rotated = Vec2(d.x * cosA - d.y * sinA, d.x * sinA + d.y * cosA)
            out.keypoints[joint] = Keypoint(center + rotated, confidence: kp.confidence)
        }
        return out
    }
}

public enum GravityMapping {
    /// Direction du haut (opposée à la gravité) dans le repère de l'image capturée (y vers le haut).
    /// - gravity : gravité de CoreMotion dans le repère de l'appareil (x à droite, y vers le haut de l'iPhone en portrait).
    /// - rotationAngle : `videoRotationAngle` appliqué à la connexion vidéo, en degrés.
    /// - mirrored : image retournée horizontalement (caméra avant).
    /// Renvoie nil si l'iPhone est presque à plat (gravité perpendiculaire à l'écran).
    public static func imageUp(gravityX gx: Double, gravityY gy: Double, gravityZ gz: Double, rotationAngle: Double, mirrored: Bool) -> Vec2? {
        let inPlane = (gx * gx + gy * gy).squareRoot()
        guard inPlane > 0.5 * max(abs(gz), 1e-6) || inPlane > 0.4 else { return nil }
        let a = rotationAngle * .pi / 180
        // Haut et droite de l'image exprimés dans le repère de l'appareil.
        let upDevice = Vec2(cos(a), sin(a))
        var rightDevice = Vec2(sin(a), -cos(a))
        if mirrored { rightDevice = rightDevice * -1 }
        let g = Vec2(gx, gy)
        // Le haut est l'opposé de la gravité.
        return Vec2(-g.dot(rightDevice), -g.dot(upDevice))
    }
}
