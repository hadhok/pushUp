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
    }

    /// Amplitude habituelle (médiane des dernières pompes), si connue.
    public var typicalAmplitude: Double? {
        guard !amplitudes.isEmpty else { return nil }
        return amplitudes.sorted()[amplitudes.count / 2]
    }

    public func threshold(referenceLength: Double) -> Double {
        let minimum = config.minAmplitudeFraction * referenceLength
        guard let typical = typicalAmplitude else { return minimum }
        return max(minimum, config.adaptiveFactor * typical)
    }

    /// 0 = en haut, 1 = descente habituelle atteinte (pour la jauge).
    public func depthProgress(value: Double, referenceLength: Double) -> Double? {
        guard let top, phase != .idle else { return nil }
        let expected = typicalAmplitude ?? 2 * threshold(referenceLength: referenceLength)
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
            phase = .up

        case .up:
            let currentTop = max(top ?? v, v)
            top = currentTop
            if currentTop - v >= th {
                // Début d'une descente : on peut mesurer l'amplitude de la pompe précédente.
                if let pending = pendingBottom, t - pending.time <= config.maxRestForAmplitude {
                    recordAmplitude(currentTop - pending.value)
                }
                pendingBottom = nil
                phase = .down
                bottom = v
            }

        case .down:
            let currentBottom = min(bottom ?? v, v)
            bottom = currentBottom
            if v - currentBottom >= th {
                phase = .up
                top = v
                pendingBottom = (currentBottom, t)
                if t - lastRepTime >= config.minRepInterval {
                    count += 1
                    lastRepTime = t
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
}

/// Lissage → hauteur tête/épaules → comptage simple. Aucune contrainte de position ni de technique.
public struct SimplePushUpPipeline: Sendable {
    public var smoother = PoseSmoother()
    public var signal = HeadHeightSignal()
    public var counter = MotionRepCounter()
    private var referenceLength: Double = 1000

    public init() {}

    public mutating func reset() {
        smoother.reset()
        signal.reset()
        counter.reset()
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
            threshold: counter.threshold(referenceLength: referenceLength)
        )
    }
}
