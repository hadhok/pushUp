import ActivityKit
import Foundation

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
