import Foundation

/// Une pompe comptée, telle qu'enregistrée pour l'analyse de fin de séance.
public struct RepSample: Sendable, Equatable, Codable {
    /// Instant où la pompe est comptée (secondes ; depuis le début de la séance une fois enregistrée).
    public var time: TimeInterval
    /// Durée de la pompe : du point haut au retour en haut.
    public var duration: TimeInterval
    /// Amplitude du mouvement (fraction de la taille de l'image), si mesurée.
    public var amplitude: Double?
    /// Score de forme 0–100 (mode Technique).
    public var score: Int?
    /// Série (séance guidée), 0 sinon.
    public var set: Int

    public init(time: TimeInterval, duration: TimeInterval, amplitude: Double? = nil, score: Int? = nil, set: Int = 0) {
        self.time = time
        self.duration = duration
        self.amplitude = amplitude
        self.score = score
        self.set = set
    }
}

/// Analyse de fin de séance : rythme, fatigue, amplitude, pauses.
public struct SessionAnalysis: Sendable, Equatable {
    public enum Tone: Sendable, Equatable { case positive, neutral, advice }

    public struct Insight: Sendable, Equatable, Identifiable {
        public var tone: Tone
        public var symbol: String
        public var text: String
        public var id: String { text }
    }

    public var repCount: Int
    /// Pompes par minute, hors pauses et repos.
    public var cadence: Double
    public var averageDuration: TimeInterval
    public var fastestDuration: TimeInterval
    public var slowestDuration: TimeInterval
    /// Variation de la durée des pompes entre le début et la fin (0,3 = 30 % plus lentes à la fin).
    public var slowdown: Double?
    /// Variation de l'amplitude entre le début et la fin (−0,2 = 20 % moins amples à la fin).
    public var amplitudeChange: Double?
    /// Variation du score de forme entre le début et la fin (en points).
    public var scoreChange: Double?
    public var averageScore: Int?
    /// Pauses de plus de `pauseThreshold` secondes au sein d'une même série.
    public var pauseCount: Int
    public var longestPause: TimeInterval
    /// Amplitude de chaque pompe rapportée à la médiane de la séance (1 = habituelle).
    public var relativeAmplitudes: [Double?]
    public var insights: [Insight]

    public static let pauseThreshold: TimeInterval = 4
    /// Au-delà, une « pompe » n'en est pas une : écartée des durées.
    public static let maxRepDuration: TimeInterval = 8
    public static let minimumReps = 3

    /// Pompes réellement comptées dans chaque série d'une séance guidée : les mouvements détectés pendant
    /// le repos (on se relève, on revient vers l'iPhone…) étaient enregistrés avec la série précédente.
    /// Garde les `setReps[i]` premières pompes de chaque série ; séance libre (`setReps` vide) : tout.
    public static func countedReps(_ samples: [RepSample], setReps: [Int]) -> [RepSample] {
        guard !setReps.isEmpty else { return samples }
        var kept: [Int: Int] = [:]
        return samples.sorted { $0.time < $1.time }.filter { rep in
            let limit = rep.set < setReps.count ? setReps[rep.set] : 0
            let n = kept[rep.set, default: 0]
            guard n < limit else { return false }
            kept[rep.set] = n + 1
            return true
        }
    }

    /// nil s'il y a trop peu de pompes pour une analyse.
    public static func analyze(_ samples: [RepSample], setReps: [Int] = []) -> SessionAnalysis? {
        let reps = countedReps(samples, setReps: setReps)
        guard reps.count >= minimumReps else { return nil }
        // Durées fiables : sans les valeurs aberrantes (mise en place, mouvements parasites).
        let durations = reps.map(\.duration).filter { $0 <= maxRepDuration }
        // Fatigue : sans la première pompe de chaque série (souvent plus lente : on se met en place).
        let firstOfSet = Set(reps.indices.filter { $0 == 0 || reps[$0].set != reps[$0 - 1].set })
        let paced = reps.indices.filter { !firstOfSet.contains($0) }.map { reps[$0].duration }.filter { $0 <= maxRepDuration }

        // Rythme : intervalles entre pompes d'une même série, pauses exclues.
        var gaps: [TimeInterval] = []
        var pauses: [TimeInterval] = []
        for (a, b) in zip(reps, reps.dropFirst()) where a.set == b.set {
            let gap = b.time - a.time
            if gap > pauseThreshold { pauses.append(gap) } else if gap > 0 { gaps.append(gap) }
        }
        let averageGap = gaps.isEmpty ? mean(durations) : mean(gaps)
        let cadence = averageGap > 0 ? 60 / averageGap : 0

        let slowdown = change(paced.count >= minimumReps ? paced : durations)

        let amplitudes = reps.map(\.amplitude)
        let measured = amplitudes.compactMap { $0 }
        let medianAmplitude = median(measured)
        let relative = amplitudes.map { a -> Double? in
            guard let a, let m = medianAmplitude, m > 0 else { return nil }
            return a / m
        }
        let amplitudeChange = measured.count == reps.count ? change(measured) : nil

        let scores = reps.compactMap(\.score).map(Double.init)
        let scoreChange: Double? = scores.count == reps.count && scores.count >= 6
            ? mean(Array(scores.suffix(scores.count / 3))) - mean(Array(scores.prefix(scores.count / 3)))
            : nil
        let averageScore = scores.isEmpty ? nil : Int(mean(scores).rounded())

        var analysis = SessionAnalysis(
            repCount: reps.count,
            cadence: cadence,
            averageDuration: mean(durations),
            fastestDuration: durations.min() ?? 0,
            slowestDuration: durations.max() ?? 0,
            slowdown: slowdown,
            amplitudeChange: amplitudeChange,
            scoreChange: scoreChange,
            averageScore: averageScore,
            pauseCount: pauses.count,
            longestPause: pauses.max() ?? 0,
            relativeAmplitudes: relative,
            insights: []
        )
        analysis.insights = analysis.makeInsights()
        return analysis
    }

    private func makeInsights() -> [Insight] {
        var result: [Insight] = []
        let cadenceText = "Rythme moyen : \(Int(cadence.rounded())) pompes par minute, \(String(format: "%.1f", averageDuration)) s par pompe."
        result.append(Insight(tone: .neutral, symbol: "metronome", text: cadenceText))

        if let slowdown {
            let pct = Int((abs(slowdown) * 100).rounded())
            if slowdown >= 0.2 {
                result.append(Insight(tone: .advice, symbol: "tortoise.fill",
                                      text: "Pompes \(pct) % plus lentes en fin de séance : la fatigue s'installe. C'est là que vous progressez !"))
            } else if slowdown <= -0.15 {
                result.append(Insight(tone: .positive, symbol: "hare.fill",
                                      text: "Pompes \(pct) % plus rapides sur la fin : vous aviez de la réserve, osez un objectif plus élevé."))
            } else {
                result.append(Insight(tone: .positive, symbol: "equal.circle.fill",
                                      text: "Rythme régulier du début à la fin 👍"))
            }
        }

        if let amplitudeChange {
            let pct = Int((abs(amplitudeChange) * 100).rounded())
            if amplitudeChange <= -0.2 {
                result.append(Insight(tone: .advice, symbol: "arrow.down.to.line",
                                      text: "Amplitude en baisse de \(pct) % sur la fin : descendez aussi bas que sur les premières pompes."))
            } else if amplitudeChange > -0.1 {
                result.append(Insight(tone: .positive, symbol: "arrow.up.and.down",
                                      text: "Amplitude constante : vos dernières pompes sont aussi profondes que les premières."))
            }
        }

        if let scoreChange, scoreChange <= -10 {
            result.append(Insight(tone: .advice, symbol: "checkmark.seal",
                                  text: "La technique se dégrade en fin de séance (\(Int(scoreChange.rounded())) points) : mieux vaut moins de pompes, bien faites."))
        }

        if pauseCount > 0 {
            let longest = Int(longestPause.rounded())
            result.append(Insight(tone: .neutral, symbol: "pause.circle",
                                  text: pauseCount == 1
                                      ? "1 pause de \(longest) s pendant l'effort."
                                      : "\(pauseCount) pauses pendant l'effort, la plus longue de \(longest) s."))
        }
        return result
    }

    /// Variation relative entre le premier et le dernier tiers (médianes, pour ne pas suivre une valeur isolée),
    /// ou entre la première et la dernière pompe s'il y en a peu.
    static func change(_ values: [Double]) -> Double? {
        guard values.count >= minimumReps else { return nil }
        let first: Double
        let last: Double
        if values.count >= 6 {
            let third = values.count / 3
            first = median(Array(values.prefix(third))) ?? 0
            last = median(Array(values.suffix(third))) ?? 0
        } else {
            first = values[0]
            last = values[values.count - 1]
        }
        guard first > 0 else { return nil }
        return last / first - 1
    }

    static func mean(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count % 2 == 0 ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }
}
