import Foundation

/// Texte d'état affiché pendant la séance (bandeau du §4.2).
public enum SessionStatus: Sendable, Equatable {
    case noPerson
    case multiplePeople
    case notInPosition
    case getReady
    case active
    case paused(PauseReason)

    public var message: String {
        switch self {
        case .noPerson: "Placez-vous dans le cadre"
        case .multiplePeople: "Une seule personne dans le champ"
        case .notInPosition: "Mettez-vous en position, bras tendus, de profil"
        case .getReady: "Tenez la position…"
        case .active: "En cours"
        case .paused(.lostTracking): "Je ne vous vois plus"
        case .paused(.leftPlank): "Série en pause"
        case .paused(.stalled): "Série en pause"
        }
    }

    public static func from(_ output: PipelineOutput, personCount: Int) -> SessionStatus {
        if personCount > 1 { return .multiplePeople }
        if let pause = output.events.compactMap({ event -> PauseReason? in
            if case .paused(let r) = event { return r } else { return nil }
        }).last {
            return .paused(pause)
        }
        if output.phase != .waiting { return .active }
        guard let m = output.metrics else { return .noPerson }
        if output.isHorizontal && m.wristBelowShoulder && m.elbowAngle >= 140 { return .getReady }
        return .notInPosition
    }
}
