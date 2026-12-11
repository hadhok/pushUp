import Foundation

/// Hauteur de la tête et des épaules dans l'image : le signal utilisé par le comptage simple.
/// Fonctionne de profil comme de face : à chaque pompe, la tête descend puis remonte.
public struct HeadHeightSignal: Sendable {
    public static let joints: [Joint] = [.nose, .leftShoulder, .rightShoulder]
    public var minConfidence: Double = 0.3

    /// Écart de chaque point à la moyenne, mémorisé quand tous sont visibles, pour éviter un saut
    /// du signal quand l'un d'eux disparaît momentanément.
    private var offsets: [Joint: Double] = [:]

    public init() {}

    public mutating func reset() { offsets.removeAll() }

    /// Hauteur (y vers le haut, en pixels), ou nil si ni le nez ni les épaules ne sont visibles.
    public mutating func value(for frame: PoseFrame) -> Double? {
        let visible: [(Joint, Double)] = Self.joints.compactMap { joint in
            frame.point(joint, minConfidence: minConfidence).map { (joint, $0.y) }
        }
        guard !visible.isEmpty else { return nil }
        if visible.count == Self.joints.count {
            let mean = visible.map(\.1).reduce(0, +) / Double(visible.count)
            for (joint, y) in visible { offsets[joint] = y - mean }
        }
        let corrected = visible.map { $0.1 - (offsets[$0.0] ?? 0) }
        return corrected.reduce(0, +) / Double(corrected.count)
    }
}

/// Comptage simple, sans contrôle de la technique : une pompe = une descente puis une remontée
/// d'amplitude suffisante. Le seuil s'adapte à l'amplitude des pompes déjà faites.
public struct MotionRepCounter: Sendable {
    public struct Config: Sendable {
        /// Amplitude minimale d'une pompe, en fraction de la longueur de référence (hauteur de l'image).
        public var minAmplitudeFraction: Double = 0.04
        /// Une fois des pompes comptées, il faut au moins cette fraction de leur amplitude habituelle.
        public var adaptiveFactor: Double = 0.45
        /// Deux pompes ne peuvent pas être comptées à moins de cet intervalle.
        public var minRepInterval: TimeInterval = 0.4
        /// Sans personne détectée pendant cette durée, on repart de zéro pour le suivi (pas pour le compte).
        public var resetAfterLost: TimeInterval = 2.5
        /// Un saut du signal plus grand que cette fraction en une image = autre détection : on repart de zéro.
        public var maxJumpFraction: Double = 0.25
        /// Une pause plus longue entre deux pompes : l'amplitude mesurée n'est pas retenue.
        public var maxRestForAmplitude: TimeInterval = 5
        /// Amplitudes mémorisées pour le seuil adaptatif.
        public var amplitudeHistory: Int = 5
        /// Avec un calibrage mémorisé (pas encore confirmé), il faut au moins cette fraction de l'amplitude calibrée.
        public var calibratedFactor: Double = 0.3
        /// Début d'une pompe : dernier instant, dans les `descentLead` secondes avant la descente, où le signal
        /// était encore en haut (à `topTolerance` × seuil près). Le temps passé à se préparer n'est pas compté.
        public var descentLead: TimeInterval = 1.5
        public var topTolerance: Double = 0.25
        /// Descente plus longue = pas une pompe (on s'est allongé, relevé, déplacé pendant le repos) :
        /// on repart de la position actuelle, sans compter.
        public var maxRepDuration: TimeInterval = 8

        public init() {}
    }

    public enum Phase: String, Sendable {
        /// Pas encore de référence (personne pas encore vue).
        case idle
        /// En haut, ou en train de remonter vers le haut.
        case up
        /// En train de descendre ou en bas.
        case down
    }

    public var config: Config
    public private(set) var count = 0
    public private(set) var phase: Phase = .idle
    /// Point le plus haut depuis la dernière pompe.
    public private(set) var top: Double?
    /// Point le plus bas de la descente en cours.
    public private(set) var bottom: Double?
    public private(set) var amplitudes: [Double] = []
    /// Amplitude d'une séance précédente (fraction de la longueur de référence), utilisée tant qu'aucune
    /// amplitude n'a été mesurée pendant cette séance.
    public var calibration: Double?
    /// Dernière pompe comptée.
    public private(set) var lastRep: MotionRep?

    /// Instant où le point haut actuel a été atteint, et point haut au début de la descente en cours.
    private var topTime: TimeInterval = 0
    private var descent: (top: Double, start: TimeInterval)?
    /// Mesures récentes en haut (phase `.up`), pour dater le début de la descente.
    private var upHistory: [(t: TimeInterval, v: Double)] = []

    private var lastValue: Double?
    private var lastSeen: TimeInterval?
    private var lastRepTime: TimeInterval = -.infinity
    /// Bas de la dernière pompe comptée : sert à mesurer son amplitude quand la suivante commence.
    private var pendingBottom: (value: Double, time: TimeInterval)?

    public init(config: Config = Config()) {
        self.config = config
    }

    public mutating func reset() {
        count = 0
        amplitudes = []
        lastRep = nil
        lastRepTime = -.infinity
        resetTracking()
    }

    private mutating func resetTracking() {
        phase = .idle
        top = nil
        bottom = nil
        lastValue = nil
        lastSeen = nil
        pendingBottom = nil
        descent = nil
        upHistory = []
    }

    /// Nombre d'amplitudes mesurées pendant cette séance.
    public var measuredAmplitudeCount: Int { amplitudes.count }

    /// Amplitude habituelle (médiane des dernières pompes), si connue.
    public var typicalAmplitude: Double? {
        guard !amplitudes.isEmpty else { return nil }
        return amplitudes.sorted()[amplitudes.count / 2]
    }

    public func threshold(referenceLength: Double) -> Double {
        let minimum = config.minAmplitudeFraction * referenceLength
        if let typical = typicalAmplitude { return max(minimum, config.adaptiveFactor * typical) }
        if let calibration { return max(minimum, config.calibratedFactor * calibration * referenceLength) }
        return minimum
    }

    /// 0 = en haut, 1 = descente habituelle atteinte (pour la jauge).
    public func depthProgress(value: Double, referenceLength: Double) -> Double? {
        guard let top, phase != .idle else { return nil }
        let expected = typicalAmplitude ?? calibration.map { $0 * referenceLength } ?? 2 * threshold(referenceLength: referenceLength)
        guard expected > 0 else { return nil }
        return max(0, min(1, (top - value) / expected))
    }

    /// Traite une mesure (nil = personne non détectée). Renvoie vrai si une pompe vient d'être comptée.
    public mutating func process(_ value: Double?, referenceLength: Double, at t: TimeInterval) -> Bool {
        guard let v = value else {
            if let seen = lastSeen, t - seen > config.resetAfterLost { resetTracking() }
            return false
        }
        if let last = lastValue, abs(v - last) > config.maxJumpFraction * referenceLength {
            resetTracking()
        }
        lastValue = v
        lastSeen = t
        let th = threshold(referenceLength: referenceLength)

        switch phase {
        case .idle:
            top = v
            bottom = v
            topTime = t
            phase = .up

        case .up:
            if v >= (top ?? v) { topTime = t }
            let currentTop = max(top ?? v, v)
            top = currentTop
            upHistory.append((t, v))
            if let first = upHistory.first, t - first.t > config.descentLead {
                upHistory.removeAll { t - $0.t > config.descentLead }
            }
            if currentTop - v >= th {
                // La pompe commence quand on quitte le haut, pas quand on s'est mis en position.
                let recentTop = upHistory.map(\.v).max() ?? currentTop
                let leftTop = upHistory.last { recentTop - $0.v <= config.topTolerance * th }?.t ?? topTime
                upHistory = []
                // Début d'une descente : on peut mesurer l'amplitude de la pompe précédente.
                if let pending = pendingBottom, t - pending.time <= config.maxRestForAmplitude {
                    recordAmplitude(recentTop - pending.value)
                }
                pendingBottom = nil
                phase = .down
                bottom = v
                // Amplitude mesurée depuis le haut récent, pas depuis une position de préparation plus haute.
                descent = (recentTop, max(topTime, leftTop))
            }

        case .down:
            if let d = descent, t - d.start > config.maxRepDuration {
                phase = .up
                top = v
                topTime = t
                bottom = v
                descent = nil
                pendingBottom = nil
                upHistory = [(t, v)]
                return false
            }
            let currentBottom = min(bottom ?? v, v)
            bottom = currentBottom
            if v - currentBottom >= th {
                phase = .up
                top = v
                topTime = t
                pendingBottom = (currentBottom, t)
                if t - lastRepTime >= config.minRepInterval {
                    count += 1
                    lastRepTime = t
                    let start = descent?.start ?? t
                    lastRep = MotionRep(start: start, end: t, amplitude: (descent?.top ?? v) - currentBottom)
                    return true
                }
            }
        }
        return false
    }

    private mutating func recordAmplitude(_ amplitude: Double) {
        // Ignore une valeur aberrante (ex. : se relever puis se remettre en position).
        if let typical = typicalAmplitude, amplitude > 2.5 * typical { return }
        amplitudes.append(amplitude)
        if amplitudes.count > config.amplitudeHistory { amplitudes.removeFirst() }
    }
}

/// Une pompe comptée par `MotionRepCounter` (amplitude dans l'unité du signal).
public struct MotionRep: Sendable, Equatable {
    /// Début de la descente (point haut).
    public var start: TimeInterval
    /// Retour en haut : instant où la pompe est comptée.
    public var end: TimeInterval
    public var amplitude: Double
    public var duration: TimeInterval { end - start }
}

/// État du calibrage, affiché pendant la séance.
public enum CalibrationState: Sendable, Equatable {
    /// Amplitude en cours d'apprentissage : `done` pompes mesurées sur `needed`.
    case learning(done: Int, needed: Int)
    /// Amplitude reprise d'une séance précédente, en attente de confirmation.
    case remembered
    /// Amplitude mesurée pendant cette séance.
    case calibrated
}

/// Comptage simple avec calibrage automatique :
/// - l'amplitude des pompes est apprise pendant la séance (seuil adaptatif de `MotionRepCounter`) ;
/// - l'amplitude d'une séance précédente sert de point de départ, pour ignorer d'emblée les petits mouvements ;
/// - si ce calibrage mémorisé est trop exigeant (iPhone plus loin, pompes moins amples), un compteur témoin
///   sans calibrage compte des pompes que le compteur principal rate : on bascule alors sur le témoin.
public struct CalibratedRepCounter: Sendable {
    /// Pompes mesurées pour considérer le calibrage comme fait.
    public static let neededMeasurements = 3

    public private(set) var main: MotionRepCounter
    private var witness: MotionRepCounter?
    private let config: MotionRepCounter.Config
    /// Calibrage de départ (nil après une bascule sur le compteur témoin).
    public private(set) var calibration: Double?
    /// Depuis quand le témoin a au moins deux pompes d'avance.
    private var witnessAheadSince: TimeInterval?
    /// Le témoin compte quelques images plus tôt que le compteur principal (seuil plus bas) :
    /// son avance doit durer pour justifier une bascule.
    public static let witnessAheadDuration: TimeInterval = 1.0

    public init(config: MotionRepCounter.Config = .init(), calibration: Double? = nil) {
        self.config = config
        self.calibration = calibration.flatMap { $0 > 0 ? $0 : nil }
        main = MotionRepCounter(config: config)
        reset()
    }

    public var count: Int { main.count }
    public var phase: MotionRepCounter.Phase { main.phase }
    public var lastRep: MotionRep? { main.lastRep }

    public var state: CalibrationState {
        if main.measuredAmplitudeCount >= Self.neededMeasurements { return .calibrated }
        if witness != nil { return .remembered }
        return .learning(done: main.measuredAmplitudeCount, needed: Self.neededMeasurements)
    }

    /// Amplitude apprise pendant la séance (fraction de la longueur de référence), à mémoriser pour la suivante.
    public func learnedAmplitude(referenceLength: Double) -> Double? {
        guard main.measuredAmplitudeCount >= Self.neededMeasurements, let typical = main.typicalAmplitude, referenceLength > 0 else {
            return nil
        }
        return typical / referenceLength
    }

    /// Remise à zéro du compte ; le calibrage est conservé (ou remplacé par l'amplitude apprise).
    public mutating func reset(referenceLength: Double? = nil) {
        if let referenceLength, let learned = learnedAmplitude(referenceLength: referenceLength) { calibration = learned }
        main = MotionRepCounter(config: config)
        main.calibration = calibration
        witness = calibration == nil ? nil : MotionRepCounter(config: config)
        witnessAheadSince = nil
    }

    public func threshold(referenceLength: Double) -> Double { main.threshold(referenceLength: referenceLength) }

    public func depthProgress(value: Double, referenceLength: Double) -> Double? {
        main.depthProgress(value: value, referenceLength: referenceLength)
    }

    public mutating func process(_ value: Double?, referenceLength: Double, at t: TimeInterval) -> Bool {
        let counted = main.process(value, referenceLength: referenceLength, at: t)
        guard var w = witness else { return counted }
        _ = w.process(value, referenceLength: referenceLength, at: t)
        if main.measuredAmplitudeCount >= 2 {
            // Le calibrage est confirmé par les mesures de la séance : plus besoin du témoin.
            witness = nil
            witnessAheadSince = nil
        } else if w.count - main.count >= 2 {
            let since = witnessAheadSince ?? t
            witnessAheadSince = since
            if t - since >= Self.witnessAheadDuration {
                // Calibrage trop exigeant : le témoin a durablement compté deux pompes de plus.
                main = w
                witness = nil
                witnessAheadSince = nil
                calibration = nil
                return true
            }
            witness = w
        } else {
            witnessAheadSince = nil
            witness = w
        }
        return counted
    }
}

/// Résultat du comptage simple pour une image.
public struct SimplePipelineOutput: Sendable {
    public var timestamp: TimeInterval
    /// Pose lissée (pour le squelette), nil si personne n'est détecté.
    public var pose: PoseFrame?
    /// Hauteur tête/épaules utilisée pour le comptage.
    public var signal: Double?
    public var count: Int
    public var phase: MotionRepCounter.Phase
    /// Vrai si une pompe vient d'être comptée sur cette image.
    public var repCompleted: Bool
    /// 0 = en haut, 1 = en bas (pour la jauge).
    public var depthProgress: Double?
    /// Seuil d'amplitude actuel, en pixels.
    public var threshold: Double
    /// Pompe qui vient d'être comptée (amplitude en fraction de la longueur de référence).
    public var rep: RepSample?
    public var calibration: CalibrationState
    /// Amplitude apprise, à mémoriser pour la prochaine séance.
    public var learnedAmplitude: Double?
}

extension RepSample {
    init(_ rep: MotionRep, referenceLength: Double) {
        self.init(time: rep.end, duration: rep.duration, amplitude: rep.amplitude / max(referenceLength, 1))
    }
}

/// Lissage → hauteur tête/épaules → comptage simple. Aucune contrainte de position ni de technique.
public struct SimplePushUpPipeline: Sendable {
    public var smoother = PoseSmoother()
    public var signal = HeadHeightSignal()
    public var counter: CalibratedRepCounter
    private var referenceLength: Double = 1000

    /// `calibration` : amplitude apprise lors d'une séance précédente (voir `learnedAmplitude`).
    public init(calibration: Double? = nil) {
        counter = CalibratedRepCounter(calibration: calibration)
    }

    public mutating func reset() {
        smoother.reset()
        signal.reset()
        counter.reset(referenceLength: referenceLength)
    }

    /// `up` : direction du haut dans l'image (gravité), pour être indépendant de l'orientation de l'iPhone.
    public mutating func process(_ frame: PoseFrame?, up: Vec2 = Vec2(0, 1), at timestamp: TimeInterval) -> SimplePipelineOutput {
        let smoothed = frame.map { smoother.smooth($0) }
        if let smoothed { referenceLength = min(smoothed.imageWidth, smoothed.imageHeight) }
        let value = smoothed.flatMap { signal.value(for: $0.aligned(up: up)) }
        let counted = counter.process(value, referenceLength: referenceLength, at: timestamp)
        return SimplePipelineOutput(
            timestamp: timestamp,
            pose: smoothed,
            signal: value,
            count: counter.count,
            phase: counter.phase,
            repCompleted: counted,
            depthProgress: value.flatMap { counter.depthProgress(value: $0, referenceLength: referenceLength) },
            threshold: counter.threshold(referenceLength: referenceLength),
            rep: counted ? counter.lastRep.map { RepSample($0, referenceLength: referenceLength) } : nil,
            calibration: counter.state,
            learnedAmplitude: counter.learnedAmplitude(referenceLength: referenceLength)
        )
    }
}
