import Foundation

/// Filtre One-Euro (Casiez et al., 2012) : lisse fortement quand le signal bouge peu,
/// et réduit la latence quand il bouge vite.
public struct OneEuroFilter: Sendable {
    public var minCutoff: Double
    public var beta: Double
    public var derivativeCutoff: Double

    private var lastValue: Double?
    private var lastDerivative: Double = 0
    private var lastTime: TimeInterval?

    public init(minCutoff: Double = 1.0, beta: Double = 0.007, derivativeCutoff: Double = 1.0) {
        self.minCutoff = minCutoff
        self.beta = beta
        self.derivativeCutoff = derivativeCutoff
    }

    private static func alpha(cutoff: Double, dt: Double) -> Double {
        let tau = 1.0 / (2 * .pi * cutoff)
        return 1.0 / (1.0 + tau / dt)
    }

    public mutating func reset() {
        lastValue = nil
        lastTime = nil
        lastDerivative = 0
    }

    public mutating func filter(_ value: Double, at time: TimeInterval) -> Double {
        guard let prev = lastValue, let prevTime = lastTime, time > prevTime else {
            lastValue = value
            lastTime = time
            return value
        }
        let dt = time - prevTime
        let rawDerivative = (value - prev) / dt
        let aD = Self.alpha(cutoff: derivativeCutoff, dt: dt)
        let derivative = aD * rawDerivative + (1 - aD) * lastDerivative
        let cutoff = minCutoff + beta * abs(derivative)
        let a = Self.alpha(cutoff: cutoff, dt: dt)
        let filtered = a * value + (1 - a) * prev
        lastValue = filtered
        lastDerivative = derivative
        lastTime = time
        return filtered
    }
}

/// Lisse chaque point du corps indépendamment. Un point non vu depuis `resetAfter` secondes repart de zéro.
public struct PoseSmoother: Sendable {
    public var minCutoff: Double
    public var beta: Double
    public var resetAfter: TimeInterval

    private struct JointFilter: Sendable {
        var x: OneEuroFilter
        var y: OneEuroFilter
        var lastSeen: TimeInterval
    }

    private var filters: [Joint: JointFilter] = [:]

    public init(minCutoff: Double = 1.2, beta: Double = 0.01, resetAfter: TimeInterval = 0.5) {
        self.minCutoff = minCutoff
        self.beta = beta
        self.resetAfter = resetAfter
    }

    public mutating func reset() { filters.removeAll() }

    public mutating func smooth(_ frame: PoseFrame) -> PoseFrame {
        var out = frame
        let t = frame.timestamp
        for (joint, kp) in frame.keypoints {
            var entry = filters[joint] ?? JointFilter(
                x: OneEuroFilter(minCutoff: minCutoff, beta: beta),
                y: OneEuroFilter(minCutoff: minCutoff, beta: beta),
                lastSeen: t
            )
            if t - entry.lastSeen > resetAfter {
                entry.x.reset()
                entry.y.reset()
            }
            let x = entry.x.filter(kp.location.x, at: t)
            let y = entry.y.filter(kp.location.y, at: t)
            entry.lastSeen = t
            filters[joint] = entry
            out.keypoints[joint] = Keypoint(Vec2(x, y), confidence: kp.confidence)
        }
        return out
    }
}
