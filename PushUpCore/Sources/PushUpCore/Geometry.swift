import Foundation

/// Vecteur / point 2D en coordonnées image (pixels), origine en bas à gauche, y vers le haut
/// (même convention que Vision, mais mise à l'échelle en pixels pour que les angles soient justes).
public struct Vec2: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    public static func + (a: Vec2, b: Vec2) -> Vec2 { Vec2(a.x + b.x, a.y + b.y) }
    public static func - (a: Vec2, b: Vec2) -> Vec2 { Vec2(a.x - b.x, a.y - b.y) }
    public static func * (a: Vec2, k: Double) -> Vec2 { Vec2(a.x * k, a.y * k) }

    public func dot(_ o: Vec2) -> Double { x * o.x + y * o.y }
    public var length: Double { (x * x + y * y).squareRoot() }
    public func distance(to o: Vec2) -> Double { (self - o).length }
}

public enum Geometry {
    /// Angle en degrés au sommet `vertex`, formé par les segments vertex→a et vertex→c (0…180).
    /// Renvoie nil si un des segments est de longueur quasi nulle.
    public static func angle(_ a: Vec2, vertex b: Vec2, _ c: Vec2) -> Double? {
        let v1 = a - b
        let v2 = c - b
        let norms = v1.length * v2.length
        guard norms > 1e-9 else { return nil }
        let cosine = max(-1, min(1, v1.dot(v2) / norms))
        return acos(cosine) * 180 / .pi
    }

    /// Inclinaison (0…90°) du segment a→b par rapport à l'horizontale.
    public static func tiltFromHorizontal(_ a: Vec2, _ b: Vec2) -> Double {
        let d = b - a
        return atan2(abs(d.y), abs(d.x)) * 180 / .pi
    }

    /// Distance verticale signée du point `p` par rapport à la droite (a, b), mesurée à l'abscisse de p.
    /// Positive si p est au-dessus de la droite. Si la droite est quasi verticale, utilise le produit vectoriel.
    public static func signedVerticalOffset(of p: Vec2, fromLine a: Vec2, _ b: Vec2) -> Double {
        let dx = b.x - a.x
        if abs(dx) > 1e-6 {
            let t = (p.x - a.x) / dx
            let lineY = a.y + t * (b.y - a.y)
            return p.y - lineY
        }
        // Droite verticale : pas de notion de dessus/dessous, on renvoie la distance perpendiculaire signée.
        return p.x - a.x
    }
}
