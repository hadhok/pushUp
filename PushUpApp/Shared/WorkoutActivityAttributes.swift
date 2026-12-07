import ActivityKit
import Foundation
import SwiftUI

/// Live Activity d'une séance (écran verrouillé et Dynamic Island). Partagé entre l'app et l'extension.
struct WorkoutActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Pompes de la séance (ou de la série en cours pour une séance guidée).
        var count: Int
        /// Total de la séance.
        var total: Int
        /// Série en cours (à partir de 1) et nombre de séries, pour une séance guidée.
        var setNumber: Int?
        var setCount: Int?
        var setTarget: Int?
        var setIsMax: Bool = false
        /// Fin du repos en cours.
        var restEnd: Date?
        var finished: Bool = false
    }

    /// « Séance libre », « Niveau 3 · Jour 2 », « Test du maximum ».
    var title: String
    var modeLabel: String
    var startedAt: Date
}

// MARK: - Widget « Aujourd'hui » (partagé entre l'app et l'extension)

/// Ce que le widget affiche, écrit par l'app dans le groupe d'apps partagé.
/// Sans groupe d'apps (compte développeur gratuit), le widget invite à ouvrir l'app.
struct WidgetSnapshot: Codable, Equatable {
    static let appGroup = "group.fr.pushup.app"
    static let key = "widgetSnapshot"
    static let kind = "TodayWidget"

    /// Jour du relevé (début de journée).
    var day: Date
    var todayTotal: Int
    var goal: Int
    /// Série en cours (aujourd'hui compris s'il est réussi).
    var streak: Int
    var jokers: Int

    var todayDone: Bool { todayTotal >= goal }

    static var store: UserDefaults? { UserDefaults(suiteName: appGroup) }

    static func load() -> WidgetSnapshot? {
        guard let data = store?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    /// Enregistre ; renvoie vrai si quelque chose a changé.
    @discardableResult
    func save() -> Bool {
        guard self != Self.load(), let data = try? JSONEncoder().encode(self) else { return false }
        Self.store?.set(data, forKey: Self.key)
        return true
    }

    /// Le même relevé vu un autre jour : compteur remis à zéro, série gardée si elle tient encore.
    func seen(on date: Date, calendar: Calendar = .current) -> WidgetSnapshot {
        let today = calendar.startOfDay(for: date)
        guard today > day else { return self }
        let days = calendar.dateComponents([.day], from: day, to: today).day ?? 0
        var s = self
        s.day = today
        s.todayTotal = 0
        s.streak = days == 1 && (todayDone || jokers > 0) ? streak : 0
        return s
    }
}

// MARK: - Formes (dessinées dans un carré de 32 × 40)

struct FlamePathShape: Shape {
    /// Points de départ puis triplets (contrôle 1, contrôle 2, arrivée) en coordonnées 32 × 40.
    let start: CGPoint
    let curves: [(CGPoint, CGPoint, CGPoint)]

    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 32, sy = rect.height / 40
        func p(_ q: CGPoint) -> CGPoint { CGPoint(x: rect.minX + q.x * sx, y: rect.minY + q.y * sy) }
        var path = Path()
        path.move(to: p(start))
        for (c1, c2, end) in curves { path.addCurve(to: p(end), control1: p(c1), control2: p(c2)) }
        path.closeSubpath()
        return path
    }
}

fileprivate func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

enum FlameShapes {
    static let outer = FlamePathShape(start: pt(16, 2), curves: [
        (pt(18, 9), pt(27, 14), pt(27, 25)), (pt(27, 33), pt(22, 38), pt(16, 38)),
        (pt(10, 38), pt(5, 33), pt(5, 25)), (pt(5, 19), pt(9, 15), pt(11, 11)),
        (pt(12, 15), pt(14, 17), pt(16, 17)), (pt(15, 12), pt(14, 7), pt(16, 2)),
    ])
    static let inner = FlamePathShape(start: pt(16, 20), curves: [
        (pt(17, 24), pt(21, 26), pt(21, 30)), (pt(21, 34), pt(19, 36), pt(16, 36)),
        (pt(13, 36), pt(11, 34), pt(11, 30)), (pt(11, 27), pt(13, 25), pt(14, 23)),
        (pt(14.5, 25), pt(15.5, 26), pt(16, 26)), (pt(15.5, 24), pt(15.4, 22), pt(16, 20)),
    ])
    static let middle = FlamePathShape(start: pt(16, 12), curves: [
        (pt(18, 17), pt(24, 20), pt(24, 27)), (pt(24, 33), pt(20, 37), pt(16, 37)),
        (pt(12, 37), pt(8, 33), pt(8, 27)), (pt(8, 23), pt(11, 20), pt(12, 17)),
        (pt(13, 20), pt(14.5, 21), pt(16, 21)), (pt(15.2, 18), pt(15, 15), pt(16, 12)),
    ])
    static let core = FlamePathShape(start: pt(16, 22), curves: [
        (pt(17, 25), pt(20, 27), pt(20, 31)), (pt(20, 34), pt(18, 36), pt(16, 36)),
        (pt(14, 36), pt(12, 34), pt(12, 31)), (pt(12, 29), pt(13.5, 27), pt(14.5, 25.5)),
        (pt(15, 27), pt(15.5, 27.5), pt(16, 27.5)), (pt(15.6, 26), pt(15.5, 24), pt(16, 22)),
    ])
}


extension Color {
    static let flameAmber = Color(red: 0xFB / 255, green: 0xBF / 255, blue: 0x24 / 255)
}
