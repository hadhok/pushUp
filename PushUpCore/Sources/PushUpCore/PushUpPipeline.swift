import Foundation

/// Résultat du traitement d'une image par le pipeline complet.
public struct PipelineOutput: Sendable {
    public var timestamp: TimeInterval
    /// Pose lissée (pour l'affichage du squelette), nil si personne n'est détecté.
    public var pose: PoseFrame?
    public var metrics: ProfileMetrics?
    public var isHorizontal: Bool
    public var events: [RepCounterEvent]
    public var phase: RepPhase
    public var validCount: Int
    public var rejectedCount: Int
    /// 0 = bras tendus, 1 = profondeur atteinte (nil si pas de mesure).
    public var depthProgress: Double?
    /// Angle du coude à atteindre pour démarrer, et angle « bras tendus » calibré.
    public var readyAngle: Double = 135
    public var upAngle: Double = 155
    public var bottomAngle: Double = 95
}

/// Enchaîne lissage → analyse de profil → comptage. Indépendant de la caméra et de Vision :
/// utilisé tel quel par l'app et par le banc de test.
public struct PushUpPipeline: Sendable {
    public var smoother = PoseSmoother()
    public var analyzer = ProfileAnalyzer()
    public var counter: RepCounter

    public init(strictness: Strictness = .standard) {
        counter = RepCounter(config: RepCounter.Config(strictness: strictness))
    }

    public var strictness: Strictness {
        get { Strictness.allCases.first { $0.thresholds == counter.config.thresholds } ?? .standard }
        set { counter.config.thresholds = newValue.thresholds }
    }

    public mutating func reset() {
        smoother.reset()
        analyzer.reset()
        counter.reset()
    }

    /// `frame` vaut nil quand Vision ne détecte personne.
    /// `up` : direction du haut dans l'image (gravité), pour être indépendant de l'orientation de l'iPhone.
    public mutating func process(_ frame: PoseFrame?, up: Vec2 = Vec2(0, 1), at timestamp: TimeInterval) -> PipelineOutput {
        let smoothed = frame.map { smoother.smooth($0) }
        let metrics = smoothed.flatMap { analyzer.analyze($0.aligned(up: up)) }
        let horizontal = metrics.map { analyzer.isHorizontal($0) } ?? false
        let events = counter.process(metrics, isHorizontal: horizontal, at: timestamp)
        return PipelineOutput(
            timestamp: timestamp,
            pose: smoothed,
            metrics: metrics,
            isHorizontal: horizontal,
            events: events,
            phase: counter.phase,
            validCount: counter.validCount,
            rejectedCount: counter.rejectedCount,
            depthProgress: metrics.map { counter.depthProgress(elbowAngle: $0.elbowAngle) },
            readyAngle: counter.readyAngle,
            upAngle: counter.upAngle,
            bottomAngle: counter.config.thresholds.bottomAngle
        )
    }
}
