import Foundation

/// Mode « au sol » : l'iPhone est posé à plat sous la tête, écran vers le haut. La caméra avant mesure la taille
/// du visage ; plus il est grand, plus la tête est proche. Chaque rapprochement suivi d'un éloignement = une pompe.
/// Tout près de l'écran, le visage peut ne plus être détecté : le compteur garde alors son état
/// et compte la pompe quand le visage réapparaît en remontant.
public struct FloorPushUpPipeline: Sendable {
    /// Longueur de référence pour les seuils du compteur (unités de `distanceProxy`).
    public static let referenceLength = 1000.0

    /// Distance approximative (unités arbitraires, ~10 par cm) à partir de la taille du visage,
    /// en fraction du plus petit côté de l'image. Un visage deux fois plus grand est deux fois plus proche.
    public static func distanceProxy(faceSize: Double) -> Double {
        100 / max(faceSize, 0.01)
    }

    public var filter = OneEuroFilter(minCutoff: 1.5, beta: 0.01)
    public var counter: CalibratedRepCounter
    private var lastSeen: TimeInterval?

    public init(calibration: Double? = nil) {
        var config = MotionRepCounter.Config()
        // Le visage peut disparaître en bas puis réapparaître un peu plus loin : on tolère de plus grands sauts.
        config.maxJumpFraction = 0.6
        config.resetAfterLost = 4
        counter = CalibratedRepCounter(config: config, calibration: calibration)
    }

    public mutating func reset() {
        filter.reset()
        counter.reset(referenceLength: Self.referenceLength)
        lastSeen = nil
    }

    /// `faceSize` : taille du plus grand visage détecté (nil si aucun).
    public mutating func process(faceSize: Double?, at t: TimeInterval) -> SimplePipelineOutput {
        var value: Double?
        if let faceSize {
            if let seen = lastSeen, t - seen > 0.5 { filter.reset() }
            value = filter.filter(Self.distanceProxy(faceSize: faceSize), at: t)
            lastSeen = t
        }
        let ref = Self.referenceLength
        let counted = counter.process(value, referenceLength: ref, at: t)
        return SimplePipelineOutput(
            timestamp: t,
            pose: nil,
            signal: value,
            count: counter.count,
            phase: counter.phase,
            repCompleted: counted,
            depthProgress: value.flatMap { counter.depthProgress(value: $0, referenceLength: ref) },
            threshold: counter.threshold(referenceLength: ref),
            rep: counted ? counter.lastRep.map { RepSample($0, referenceLength: ref) } : nil,
            calibration: counter.state,
            learnedAmplitude: counter.learnedAmplitude(referenceLength: ref)
        )
    }
}
