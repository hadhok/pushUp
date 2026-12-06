import Foundation

/// Niveau de sévérité de la validation (§5.5).
public enum Strictness: String, CaseIterable, Sendable, Codable {
    case lenient, standard, strict

    public var thresholds: RepThresholds {
        switch self {
        case .lenient: RepThresholds(upAngle: 145, bottomAngle: 105, alignmentTolerance: 30)
        case .standard: RepThresholds(upAngle: 155, bottomAngle: 95, alignmentTolerance: 20)
        case .strict: RepThresholds(upAngle: 160, bottomAngle: 85, alignmentTolerance: 12)
        }
    }

    public var label: String {
        switch self {
        case .lenient: "Souple"
        case .standard: "Standard"
        case .strict: "Stricte"
        }
    }
}

public struct RepThresholds: Sendable, Equatable {
    /// Angle du coude au-dessus duquel les bras sont considérés tendus.
    public var upAngle: Double
    /// Angle du coude sous lequel la profondeur est atteinte.
    public var bottomAngle: Double
    /// Écart d'alignement toléré (en degrés, de part et d'autre de 180°).
    public var alignmentTolerance: Double

    public init(upAngle: Double, bottomAngle: Double, alignmentTolerance: Double) {
        self.upAngle = upAngle
        self.bottomAngle = bottomAngle
        self.alignmentTolerance = alignmentTolerance
    }
}

public enum FormFault: String, Sendable, Codable, CaseIterable {
    case partialDepth
    case incompleteLockout
    case hipsSagging
    case hipsTooHigh
    case kneesOnGround
    case tooFast

    /// Message court, affiché et prononcé par le coach.
    public var feedback: String {
        switch self {
        case .partialDepth: "Plus bas"
        case .incompleteLockout: "Tendez les bras"
        case .hipsSagging: "Gainez, remontez les hanches"
        case .hipsTooHigh: "Baissez les hanches"
        case .kneesOnGround: "Genoux décollés"
        case .tooFast: "Contrôlez la descente"
        }
    }
}

public struct RepResult: Sendable, Equatable {
    public var isValid: Bool
    /// Défauts qui ont entraîné le rejet.
    public var rejectionFaults: [FormFault]
    /// Défauts signalés à titre d'avertissement (répétition quand même validée).
    public var warnings: [FormFault]
    public var startTime: TimeInterval
    public var endTime: TimeInterval
    public var minElbowAngle: Double
    public var minAlignment: Double?
    public var maxAlignment: Double?
    /// Score de forme 0–100 (§5.6).
    public var formScore: Int

    public var duration: TimeInterval { endTime - startTime }
    public var allFaults: [FormFault] { rejectionFaults + warnings }
}

public enum PauseReason: String, Sendable, Equatable {
    case lostTracking
    case leftPlank
    case stalled
}

public enum RepCounterEvent: Sendable, Equatable {
    /// La personne est en position haute depuis assez longtemps : la série démarre.
    case ready
    case rep(RepResult)
    case paused(PauseReason)
}

public enum RepPhase: String, Sendable {
    /// En attente de la position de départ (planche bras tendus).
    case waiting
    case up
    case descending
    /// Profondeur atteinte, en train de remonter.
    case ascending
}

/// Machine à états d'une répétition (§5.5) + validation de la forme (§5.6).
public struct RepCounter: Sendable {
    public struct Config: Sendable {
        public var thresholds: RepThresholds
        public var hysteresis: Double = 15
        /// Une « répétition » plus courte est considérée comme du bruit et ignorée.
        public var minRepDuration: TimeInterval = 0.6
        /// En dessous, avertissement « trop rapide ».
        public var fastRepDuration: TimeInterval = 0.8
        /// Durée de maintien en position haute avant de démarrer.
        public var readyHoldDuration: TimeInterval = 1.0
        public var lostTrackingTimeout: TimeInterval = 2.0
        public var stallTimeout: TimeInterval = 8.0
        /// Part minimale d'images bien alignées pour valider la répétition.
        public var minAlignedRatio: Double = 0.8
        /// En dessous de cette part (mais au-dessus du minimum), simple avertissement.
        public var warnAlignedRatio: Double = 0.95
        /// Une descente moins ample que ça (depuis la position haute) n'est pas comptée comme une tentative.
        public var minDipForRejection: Double = 30
        /// En remontée, redescendre de plus que ça sans avoir tendu les bras = verrouillage incomplet.
        public var lockoutRegression: Double = 20
        /// Genou plus fléchi que ça sur plus de la moitié de la répétition = genoux au sol.
        public var bentKneeAngle: Double = 140
        /// Pour démarrer, bras « assez » tendus : jusqu'à cet écart sous `upAngle`. Vision sous-estime souvent
        /// l'angle d'un bras tendu ; l'angle de verrouillage est ensuite calibré sur la personne.
        public var readyMargin: Double = 20
        /// Angle de verrouillage calibré = angle mesuré bras tendus (pendant le maintien) moins cette marge.
        public var lockoutCalibrationMargin: Double = 8
        /// Écart minimal entre l'angle de verrouillage et la profondeur.
        public var minRange: Double = 35

        public init(strictness: Strictness = .standard) {
            thresholds = strictness.thresholds
        }
    }

    private struct RepAccumulator {
        var startTime: TimeInterval
        var minElbow: Double
        var maxElbowSinceBottom: Double = 0
        var reachedBottom = false
        var alignmentSamples = 0
        var alignedSamples = 0
        var saggingSamples = 0
        var piking = 0
        var minAlignment: Double?
        var maxAlignment: Double?
        var kneeSamples = 0
        var bentKneeSamples = 0

        init(startTime: TimeInterval, elbow: Double) {
            self.startTime = startTime
            self.minElbow = elbow
        }

        mutating func add(_ m: ProfileMetrics, tolerance: Double, bentKneeAngle: Double) {
            minElbow = min(minElbow, m.elbowAngle)
            if reachedBottom { maxElbowSinceBottom = max(maxElbowSinceBottom, m.elbowAngle) }
            if let a = m.alignmentDeviation {
                alignmentSamples += 1
                if abs(a) <= tolerance { alignedSamples += 1 } else if a < 0 { saggingSamples += 1 } else { piking += 1 }
                minAlignment = min(minAlignment ?? a, a)
                maxAlignment = max(maxAlignment ?? a, a)
            }
            if let k = m.kneeAngle {
                kneeSamples += 1
                if k < bentKneeAngle { bentKneeSamples += 1 }
            }
        }
    }

    public var config: Config
    public private(set) var phase: RepPhase = .waiting
    public private(set) var validCount = 0
    public private(set) var rejectedCount = 0
    public private(set) var reps: [RepResult] = []

    private var readySince: TimeInterval?
    /// Plus grand angle du coude pendant le maintien de départ.
    private var holdPeak: Double = 0
    /// Angle « bras tendus » calibré sur la personne (au plus `thresholds.upAngle`).
    public private(set) var upAngle: Double
    private var lostSince: TimeInterval?
    private var current: RepAccumulator?

    public init(config: Config = Config()) {
        self.config = config
        upAngle = config.thresholds.upAngle
    }

    /// Angle du coude à partir duquel le maintien de départ commence.
    public var readyAngle: Double {
        max(config.thresholds.bottomAngle + config.minRange, config.thresholds.upAngle - config.readyMargin)
    }

    public mutating func reset() {
        phase = .waiting
        validCount = 0
        rejectedCount = 0
        reps = []
        readySince = nil
        lostSince = nil
        current = nil
        holdPeak = 0
        upAngle = config.thresholds.upAngle
    }

    /// Progression de la descente pour l'affichage : 0 = bras tendus, 1 = profondeur atteinte.
    public func depthProgress(elbowAngle: Double) -> Double {
        let bottom = config.thresholds.bottomAngle
        return max(0, min(1, (upAngle - elbowAngle) / max(upAngle - bottom, 1)))
    }

    /// Traite une image. `metrics` vaut nil si la personne n'est pas visible.
    /// `isHorizontal` indique si le corps est en position de pompe.
    public mutating func process(_ metrics: ProfileMetrics?, isHorizontal: Bool, at t: TimeInterval) -> [RepCounterEvent] {
        var th = config.thresholds

        if phase == .waiting {
            if let m = metrics, isHorizontal, m.wristBelowShoulder, m.elbowAngle >= readyAngle {
                let since = readySince ?? t
                if readySince == nil { holdPeak = 0 }
                readySince = since
                holdPeak = max(holdPeak, m.elbowAngle)
                if t - since >= config.readyHoldDuration {
                    // Calibrage : bras tendus = angle maximal mesuré pendant le maintien, moins une marge.
                    upAngle = min(th.upAngle, max(th.bottomAngle + config.minRange, holdPeak - config.lockoutCalibrationMargin))
                    phase = .up
                    readySince = nil
                    lostSince = nil
                    return [.ready]
                }
            } else {
                readySince = nil
            }
            return []
        }
        th.upAngle = upAngle

        // Série en cours : perte de la personne ou sortie de la position de pompe.
        guard let m = metrics, isHorizontal else {
            let since = lostSince ?? t
            lostSince = since
            if t - since >= config.lostTrackingTimeout {
                return [pause(metrics == nil ? .lostTracking : .leftPlank)]
            }
            return []
        }
        lostSince = nil

        if let acc = current, t - acc.startTime > config.stallTimeout {
            return [pause(.stalled)]
        }

        var events: [RepCounterEvent] = []
        let elbow = m.elbowAngle

        switch phase {
        case .waiting:
            break

        case .up:
            if elbow < th.upAngle - config.hysteresis {
                var acc = RepAccumulator(startTime: t, elbow: elbow)
                acc.add(m, tolerance: th.alignmentTolerance, bentKneeAngle: config.bentKneeAngle)
                current = acc
                phase = .descending
            }

        case .descending:
            current?.add(m, tolerance: th.alignmentTolerance, bentKneeAngle: config.bentKneeAngle)
            if elbow <= th.bottomAngle {
                current?.reachedBottom = true
                current?.maxElbowSinceBottom = elbow
                phase = .ascending
            } else if elbow >= th.upAngle, let acc = current {
                // Remonté sans atteindre la profondeur.
                if th.upAngle - acc.minElbow >= config.minDipForRejection {
                    events.append(record(acc, end: t, forced: [.partialDepth]))
                }
                current = nil
                phase = .up
            }

        case .ascending:
            current?.add(m, tolerance: th.alignmentTolerance, bentKneeAngle: config.bentKneeAngle)
            guard let acc = current else { phase = .up; break }
            if elbow >= th.upAngle {
                if t - acc.startTime >= config.minRepDuration {
                    events.append(record(acc, end: t, forced: []))
                }
                current = nil
                phase = .up
            } else if acc.maxElbowSinceBottom - elbow > config.lockoutRegression,
                      acc.maxElbowSinceBottom > th.bottomAngle + config.lockoutRegression {
                // Redescend sans avoir tendu les bras.
                events.append(record(acc, end: t, forced: [.incompleteLockout]))
                var next = RepAccumulator(startTime: t, elbow: elbow)
                next.add(m, tolerance: th.alignmentTolerance, bentKneeAngle: config.bentKneeAngle)
                current = next
                phase = .descending
            }
        }
        return events
    }

    private mutating func pause(_ reason: PauseReason) -> RepCounterEvent {
        phase = .waiting
        current = nil
        lostSince = nil
        readySince = nil
        return .paused(reason)
    }

    private mutating func record(_ acc: RepAccumulator, end: TimeInterval, forced: [FormFault]) -> RepCounterEvent {
        var th = config.thresholds
        th.upAngle = upAngle
        var rejection = forced
        var warnings: [FormFault] = []

        let alignedRatio = acc.alignmentSamples > 0 ? Double(acc.alignedSamples) / Double(acc.alignmentSamples) : 1
        let alignmentFault: FormFault = acc.saggingSamples >= acc.piking ? .hipsSagging : .hipsTooHigh
        if alignedRatio < config.minAlignedRatio {
            rejection.append(alignmentFault)
        } else if alignedRatio < config.warnAlignedRatio {
            warnings.append(alignmentFault)
        }

        if acc.kneeSamples > 0, Double(acc.bentKneeSamples) / Double(acc.kneeSamples) > 0.5 {
            rejection.append(.kneesOnGround)
        }

        let duration = end - acc.startTime
        if duration < config.fastRepDuration {
            warnings.append(.tooFast)
        }

        // Score de forme : 40 amplitude + 20 verrouillage + 30 alignement + 10 tempo.
        let depthScore = 40 * max(0, min(1, (th.upAngle - acc.minElbow) / (th.upAngle - th.bottomAngle)))
        let lockoutScore: Double = forced.contains(.incompleteLockout) ? 0 : 20
        let alignmentScore = 30 * alignedRatio
        let tempoScore = 10 * min(1, duration / config.fastRepDuration)
        let score = Int((depthScore + lockoutScore + alignmentScore + tempoScore).rounded())

        let result = RepResult(
            isValid: rejection.isEmpty,
            rejectionFaults: rejection,
            warnings: warnings,
            startTime: acc.startTime,
            endTime: end,
            minElbowAngle: acc.minElbow,
            minAlignment: acc.minAlignment,
            maxAlignment: acc.maxAlignment,
            formScore: max(0, min(100, score))
        )
        if result.isValid { validCount += 1 } else { rejectedCount += 1 }
        reps.append(result)
        return .rep(result)
    }
}
