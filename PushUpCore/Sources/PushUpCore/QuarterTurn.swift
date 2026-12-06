import Foundation

/// Rotation d'un quart de tour appliquée à l'image avant la détection.
/// L'outil de détection d'Apple repère mieux les personnes debout : quand il ne trouve personne
/// (corps à l'horizontale), on réessaie en faisant pivoter l'image, puis on ramène les points
/// dans le repère de l'image d'origine.
/// Coordonnées normalisées (0…1), origine en bas à gauche, y vers le haut.
public enum QuarterTurn: String, CaseIterable, Sendable {
    case none
    case clockwise
    case counterClockwise

    /// Point de l'image d'origine → point de l'image pivotée.
    public func rotate(x: Double, y: Double) -> (x: Double, y: Double) {
        switch self {
        case .none: (x, y)
        case .clockwise: (y, 1 - x)
        case .counterClockwise: (1 - y, x)
        }
    }

    /// Point de l'image pivotée → point de l'image d'origine.
    public func unrotate(x: Double, y: Double) -> (x: Double, y: Double) {
        switch self {
        case .none: (x, y)
        case .clockwise: (1 - y, x)
        case .counterClockwise: (y, 1 - x)
        }
    }
}
