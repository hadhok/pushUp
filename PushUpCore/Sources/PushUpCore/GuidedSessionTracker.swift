import Foundation

/// Déroulé d'une séance guidée : séries, repos, fin automatique. Alimenté par le compteur total de pompes
/// (les pompes faites pendant le repos sont ignorées). Les temps sont en secondes, sur l'horloge des images.
public struct GuidedSessionTracker: Sendable {
    public enum Phase: Sendable, Equatable {
        case counting
        case resting(until: TimeInterval)
        case finished
    }

    public enum Event: Sendable, Equatable {
        case setCompleted(index: Int, reps: Int, isLast: Bool)
        case restOver(nextIndex: Int)
        case finished
    }

    /// Série « max » : fin automatique après ce délai sans pompe, une fois le minimum atteint.
    public static let maxSetIdle: TimeInterval = 8
    /// Toute série : fin automatique après ce délai sans pompe (au moins une pompe faite).
    public static let setIdle: TimeInterval = 15

    public let plan: PlannedSession
    public private(set) var setIndex = 0
    public private(set) var setReps: [Int] = []
    public private(set) var phase: Phase = .counting
    /// Pompes de la série en cours.
    public private(set) var currentCount = 0

    private var setStartTotal = 0
    private var lastTotal = 0
    private var lastRepAt: TimeInterval?

    public init(plan: PlannedSession) {
        self.plan = plan
    }

    public var currentSet: SetPlan? { setIndex < plan.sets.count ? plan.sets[setIndex] : nil }
    public var isFinished: Bool { phase == .finished }

    public func restRemaining(now: TimeInterval) -> TimeInterval? {
        if case .resting(let until) = phase { return max(0, until - now) }
        return nil
    }

    /// Séries réalisées, y compris la série en cours si on arrête avant la fin.
    public var resultReps: [Int] {
        var reps = setReps
        if phase == .counting && currentCount > 0 { reps.append(currentCount) }
        return reps
    }

    /// À appeler à chaque image avec le total de pompes comptées depuis le début de la séance.
    public mutating func update(total: Int, now: TimeInterval) -> [Event] {
        let newRep = total > lastTotal
        lastTotal = total
        switch phase {
        case .counting:
            currentCount = total - setStartTotal
            if newRep { lastRepAt = now }
            guard let set = currentSet else { return [] }
            if !set.isMax && currentCount >= set.target {
                return completeSet(now: now)
            }
            if let last = lastRepAt, currentCount > 0 {
                let idle = now - last
                if set.isMax && currentCount >= max(1, set.target) && idle >= Self.maxSetIdle {
                    return completeSet(now: now)
                }
                if idle >= Self.setIdle {
                    return completeSet(now: now)
                }
            }
            return []
        case .resting(let until):
            return now >= until ? startNextSet() : []
        case .finished:
            return []
        }
    }

    /// L'utilisateur termine la série en cours.
    public mutating func endSet(now: TimeInterval) -> [Event] {
        phase == .counting ? completeSet(now: now) : []
    }

    public mutating func skipRest() -> [Event] {
        if case .resting = phase { return startNextSet() }
        return []
    }

    private mutating func completeSet(now: TimeInterval) -> [Event] {
        setReps.append(currentCount)
        let index = setIndex
        if index >= plan.sets.count - 1 {
            phase = .finished
            return [.setCompleted(index: index, reps: currentCount, isLast: true), .finished]
        }
        phase = .resting(until: now + Double(plan.restSeconds))
        return [.setCompleted(index: index, reps: currentCount, isLast: false)]
    }

    private mutating func startNextSet() -> [Event] {
        setIndex += 1
        setStartTotal = lastTotal
        currentCount = 0
        lastRepAt = nil
        phase = .counting
        return [.restOver(nextIndex: setIndex)]
    }
}
