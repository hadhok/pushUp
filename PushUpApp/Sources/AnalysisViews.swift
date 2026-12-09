import Charts
import PushUpCore
import SwiftUI

/// Analyse de fin de séance : rythme, fatigue, amplitude, conseils.
struct SessionAnalysisView: View {
    let reps: [RepSample]
    /// Pompes de chaque série (séance guidée) : les mouvements pendant les repos sont écartés.
    var setReps: [Int] = []

    private struct Point: Identifiable {
        let index: Int
        let duration: Double
        let amplitude: Double?
        let set: Int
        var id: Int { index }
    }

    var body: some View {
        if let analysis = SessionAnalysis.analyze(reps, setReps: setReps) {
            let points = SessionAnalysis.countedReps(reps, setReps: setReps).enumerated().map { i, rep in
                Point(index: i + 1, duration: rep.duration, amplitude: analysis.relativeAmplitudes[safe: i] ?? nil, set: rep.set)
            }
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    StatTile(value: "\(Int(analysis.cadence.rounded()))", label: "pompes / min")
                    StatTile(value: String(format: "%.1f s", analysis.averageDuration), label: "par pompe")
                    if let score = analysis.averageScore {
                        StatTile(value: "\(score)", label: "score forme")
                    } else {
                        StatTile(value: String(format: "%.1f–%.1f", analysis.fastestDuration, analysis.slowestDuration), label: "s (min–max)")
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Durée de chaque pompe")
                        .font(.subheadline.bold())
                    Chart(points) { p in
                        BarMark(x: .value("Pompe", p.index), y: .value("Durée (s)", p.duration))
                            .foregroundStyle(by: .value("Série", "Série \(p.set + 1)"))
                            .cornerRadius(3)
                    }
                    .chartLegend(Set(points.map(\.set)).count > 1 ? .visible : .hidden)
                    .chartYAxisLabel("s")
                    .frame(height: 150)
                }

                if points.contains(where: { $0.amplitude != nil }) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Amplitude (100 % = habituelle)")
                            .font(.subheadline.bold())
                        Chart(points.filter { $0.amplitude != nil }) { p in
                            LineMark(x: .value("Pompe", p.index), y: .value("Amplitude", (p.amplitude ?? 0) * 100))
                                .interpolationMethod(.catmullRom)
                                .foregroundStyle(.orange)
                            PointMark(x: .value("Pompe", p.index), y: .value("Amplitude", (p.amplitude ?? 0) * 100))
                                .foregroundStyle(.orange)
                                .symbolSize(18)
                            RuleMark(y: .value("Habituelle", 100))
                                .foregroundStyle(.secondary)
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        }
                        .chartYAxisLabel("%")
                        .frame(height: 120)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    ForEach(analysis.insights) { insight in
                        Label {
                            Text(insight.text)
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: insight.symbol)
                                .foregroundStyle(color(insight.tone))
                        }
                        .font(.subheadline)
                    }
                }
            }
        } else {
            Text("Pas assez de pompes détaillées pour une analyse (au moins \(SessionAnalysis.minimumReps), comptées par la caméra).")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func color(_ tone: SessionAnalysis.Tone) -> Color {
        switch tone {
        case .positive: .green
        case .neutral: .blue
        case .advice: .orange
        }
    }
}

private struct StatTile: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.headline.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(.background.tertiary, in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Médaille d'un badge (grisée tant qu'il n'est pas débloqué).
struct BadgeMedal: View {
    let badge: Badge
    var unlocked = true
    var size: CGFloat = 56

    var body: some View {
        ZStack {
            Circle()
                .fill(unlocked
                      ? AnyShapeStyle(LinearGradient(colors: [.orange, .pink], startPoint: .topLeading, endPoint: .bottomTrailing))
                      : AnyShapeStyle(Color.secondary.opacity(0.18)))
            Image(systemName: badge.symbol)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(unlocked ? .white : .secondary)
        }
        .frame(width: size, height: size)
        .accessibilityLabel("\(badge.title)\(unlocked ? "" : ", pas encore débloqué")")
    }
}

/// « Nouveaux badges » en fin de séance.
struct NewBadgesView: View {
    let badges: [Badge]

    var body: some View {
        VStack(spacing: 10) {
            Text(badges.count > 1 ? "Nouveaux badges ! 🏅" : "Nouveau badge ! 🏅")
                .font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(badges) { badge in
                        VStack(spacing: 4) {
                            BadgeMedal(badge: badge)
                            Text(badge.title)
                                .font(.caption.bold())
                            Text(badge.detail)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .frame(width: 110)
                        }
                    }
                }
                .padding(.horizontal)
            }
        }
    }
}

/// Détail d'une séance de l'historique.
struct SessionDetailView: View {
    let session: WorkoutSession

    var body: some View {
        List {
            Section {
                LabeledContent("Pompes", value: "\(session.count)")
                LabeledContent("Date", value: session.startedAt.formatted(date: .abbreviated, time: .shortened))
                if session.duration > 0 {
                    LabeledContent("Durée", value: Duration.seconds(session.duration).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated)))
                }
                if let mode = session.detectionMode {
                    LabeledContent("Mode", value: mode.label)
                }
                if let program = session.programLabel {
                    LabeledContent("Programme", value: program)
                }
                if !session.setReps.isEmpty {
                    LabeledContent("Séries", value: session.setReps.map(String.init).joined(separator: " · "))
                }
            }
            if !session.isManual {
                Section("Analyse") {
                    SessionAnalysisView(reps: session.reps, setReps: session.setReps)
                        .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle(session.startedAt.formatted(.dateTime.weekday(.wide).day().month()))
        .navigationBarTitleDisplayMode(.inline)
    }
}
