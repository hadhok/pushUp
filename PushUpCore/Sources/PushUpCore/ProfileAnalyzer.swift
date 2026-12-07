import Foundation

/// Mesures d'une image en mode Profil (§5.4 des specs).
public struct ProfileMetrics: Sendable, Equatable {
    public var timestamp: TimeInterval
    /// Côté du corps utilisé (le plus visible).
    public var side: BodySide
    /// Angle du coude (épaule, coude, poignet), en degrés. 180 = bras tendu.
    public var elbowAngle: Double
    /// Écart d'alignement signé en degrés : 180 − angle(épaule, hanche, pied).
    /// Positif = hanches trop hautes (fesses en l'air), négatif = hanches qui s'affaissent.
    /// nil si ni la cheville ni le genou ne sont visibles.
    public var alignmentDeviation: Double?
    /// Inclinaison du corps (épaule → pied) par rapport à l'horizontale, en degrés.
    public var bodyTilt: Double
    /// Angle du genou (hanche, genou, cheville) si visible. ~180 = jambe tendue.
    public var kneeAngle: Double?
    /// Vrai si les poignets sont sous les épaules (position d'appui sur les mains).
    public var wristBelowShoulder: Bool
    /// Hauteur épaule − poignet, divisée par la longueur du bras (≈1 bras tendu, ≈0 en bas).
    public var normalizedShoulderHeight: Double
    /// Écart entre les deux épaules divisé par la longueur du buste (épaule → hanche), si les deux épaules
    /// sont visibles. ≈ 0 à 0,4 de profil ; au-delà de 0,6 la personne fait face à la caméra.
    public var shoulderWidthRatio: Double?

    /// Filmé de face : le buste paraît vertical, l'inclinaison et le gainage ne sont pas mesurables.
    public var facingCamera: Bool { (shoulderWidthRatio ?? 0) > ProfileAnalyzer.facingRatio }

    public init(
        timestamp: TimeInterval, side: BodySide, elbowAngle: Double, alignmentDeviation: Double?,
        bodyTilt: Double, kneeAngle: Double?, wristBelowShoulder: Bool, normalizedShoulderHeight: Double,
        shoulderWidthRatio: Double? = nil
    ) {
        self.timestamp = timestamp
        self.side = side
        self.elbowAngle = elbowAngle
        self.alignmentDeviation = alignmentDeviation
        self.bodyTilt = bodyTilt
        self.kneeAngle = kneeAngle
        self.wristBelowShoulder = wristBelowShoulder
        self.normalizedShoulderHeight = normalizedShoulderHeight
        self.shoulderWidthRatio = shoulderWidthRatio
    }
}

/// Transforme une `PoseFrame` en `ProfileMetrics` : choix du côté visible, calcul des angles.
public struct ProfileAnalyzer: Sendable {
    /// Au-delà de ce rapport largeur d'épaules / buste, la personne est filmée de face.
    public static let facingRatio = 0.6

    public struct Config: Sendable {
        /// Confiance minimale pour utiliser un point (§5.2).
        public var minConfidence: Double = 0.3
        /// Le corps est considéré horizontal (position de pompe) sous cette inclinaison.
        public var maxPlankTilt: Double = 35
        /// Avantage de confiance moyen nécessaire pour changer de côté.
        public var sideSwitchMargin: Double = 0.15
        /// Nombre d'images consécutives où l'autre côté est meilleur avant de basculer.
        public var sideSwitchFrames: Int = 10

        public init() {}
    }

    public var config: Config
    public private(set) var currentSide: BodySide?
    private var betterOtherSideFrames = 0

    public init(config: Config = Config()) {
        self.config = config
    }

    public mutating func reset() {
        currentSide = nil
        betterOtherSideFrames = 0
    }

    /// Le corps est-il en position de pompe (horizontal) ?
    public func isHorizontal(_ m: ProfileMetrics) -> Bool { m.bodyTilt <= config.maxPlankTilt }

    private func sideScore(_ frame: PoseFrame, _ side: BodySide) -> Double {
        let core: [Joint] = [side.shoulder, side.elbow, side.wrist, side.hip]
        return core.map { frame.confidence($0) }.reduce(0, +) / Double(core.count)
    }

    private mutating func chooseSide(_ frame: PoseFrame) -> BodySide {
        let left = sideScore(frame, .left)
        let right = sideScore(frame, .right)
        guard let current = currentSide else {
            let side: BodySide = left >= right ? .left : .right
            currentSide = side
            return side
        }
        let currentScore = current == .left ? left : right
        let otherScore = current == .left ? right : left
        if otherScore > currentScore + config.sideSwitchMargin {
            betterOtherSideFrames += 1
            if betterOtherSideFrames >= config.sideSwitchFrames {
                currentSide = current.opposite
                betterOtherSideFrames = 0
            }
        } else {
            betterOtherSideFrames = 0
        }
        return currentSide ?? current
    }

    /// Renvoie nil si les points indispensables (épaule, coude, poignet, hanche) ne sont pas visibles.
    public mutating func analyze(_ frame: PoseFrame) -> ProfileMetrics? {
        let preferred = chooseSide(frame)
        // Si le côté choisi n'a pas les points essentiels sur cette image, on tente l'autre côté.
        for side in [preferred, preferred.opposite] {
            if let m = metrics(frame, side: side) { return m }
        }
        return nil
    }

    private func metrics(_ frame: PoseFrame, side: BodySide) -> ProfileMetrics? {
        let c = config.minConfidence
        guard
            let shoulder = frame.point(side.shoulder, minConfidence: c),
            let elbow = frame.point(side.elbow, minConfidence: c),
            let wrist = frame.point(side.wrist, minConfidence: c),
            let hip = frame.point(side.hip, minConfidence: c),
            let elbowAngle = Geometry.angle(shoulder, vertex: elbow, wrist)
        else { return nil }

        let knee = frame.point(side.knee, minConfidence: c)
        let ankle = frame.point(side.ankle, minConfidence: c)
        let foot = ankle ?? knee

        var alignment: Double?
        if let foot, let angle = Geometry.angle(shoulder, vertex: hip, foot) {
            let offset = Geometry.signedVerticalOffset(of: hip, fromLine: shoulder, foot)
            let deviation = 180 - angle
            alignment = offset >= 0 ? deviation : -deviation
        }

        let tilt = Geometry.tiltFromHorizontal(shoulder, foot ?? hip)

        var kneeAngle: Double?
        if let knee, let ankle {
            kneeAngle = Geometry.angle(hip, vertex: knee, ankle)
        }

        var widthRatio: Double?
        let torso = shoulder.distance(to: hip)
        if let other = frame.point(side.opposite.shoulder, minConfidence: c), torso > 1e-6 {
            widthRatio = shoulder.distance(to: other) / torso
        }

        let armLength = shoulder.distance(to: elbow) + elbow.distance(to: wrist)
        let shoulderHeight = armLength > 1e-6 ? (shoulder.y - wrist.y) / armLength : 0

        return ProfileMetrics(
            timestamp: frame.timestamp,
            side: side,
            elbowAngle: elbowAngle,
            alignmentDeviation: alignment,
            bodyTilt: tilt,
            kneeAngle: kneeAngle,
            wristBelowShoulder: wrist.y < shoulder.y,
            normalizedShoulderHeight: shoulderHeight,
            shoulderWidthRatio: widthRatio
        )
    }
}
