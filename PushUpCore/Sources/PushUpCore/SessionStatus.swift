import Foundation

/// Texte d'état affiché pendant la séance (bandeau du §4.2).
public enum SessionStatus: Sendable, Equatable {
    case noPerson
    case multiplePeople
    case notInPosition
    /// Filmé de face alors que le mode « bien faites » demande un profil.
    case facingCamera
    case getReady
    case active
    case paused(PauseReason)

    public var message: String {
        switch self {
        case .noPerson: "Placez-vous dans le cadre"
        case .multiplePeople: "Une seule personne dans le champ"
        case .notInPosition: "Mettez-vous en position, bras tendus, de profil"
        case .facingCamera: "Vous êtes de face : posez l'iPhone sur le côté, à 2 m"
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
        if output.isHorizontal && m.wristBelowShoulder && m.elbowAngle >= output.readyAngle { return .getReady }
        if !output.isHorizontal && m.facingCamera { return .facingCamera }
        return .notInPosition
    }
}

/// Une condition de départ du mode Technique, affichée en liste pendant la mise en place.
public struct FormCheck: Sendable, Equatable, Identifiable {
    public var id: String
    public var label: String
    public var ok: Bool
    /// Facultative : n'empêche pas de démarrer.
    public var required: Bool
    /// Mesure actuelle (ex. « 128° / 135° »).
    public var detail: String?

    /// Ce qu'il faut pour que la série démarre, avec l'état de chaque condition.
    public static func checklist(_ output: PipelineOutput) -> [FormCheck] {
        let m = output.metrics
        var checks = [
            FormCheck(id: "body", label: "Épaule, coude, poignet et hanche visibles", ok: m != nil, required: true, detail: nil),
            FormCheck(id: "feet", label: "Jambes visibles (pour vérifier le gainage)", ok: m?.alignmentDeviation != nil, required: false, detail: nil),
        ]
        guard let m else { return checks }
        checks += [
            !output.isHorizontal && m.facingCamera
                ? FormCheck(id: "horizontal", label: "De profil : l'iPhone sur le côté", ok: false, required: true,
                            detail: "vous êtes de face")
                : FormCheck(id: "horizontal", label: "Corps à l'horizontale", ok: output.isHorizontal, required: true,
                            detail: "inclinaison \(Int(m.bodyTilt))°"),
            FormCheck(id: "hands", label: "Mains au sol, sous les épaules", ok: m.wristBelowShoulder, required: true, detail: nil),
            FormCheck(id: "arms", label: "Bras tendus", ok: m.elbowAngle >= output.readyAngle, required: true,
                      detail: "\(Int(m.elbowAngle))° / \(Int(output.readyAngle))°"),
        ]
        return checks
    }
}
