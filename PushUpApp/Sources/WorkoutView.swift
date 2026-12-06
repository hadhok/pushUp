import PushUpCore
import SwiftUI
import UIKit

/// Écran de séance : aperçu caméra, compteur géant (ou série en cours et repos pour une séance guidée).
struct WorkoutView: View {
    @Bindable var model: WorkoutModel
    /// Appelé quand l'utilisateur termine la séance.
    var onFinish: () -> Void

    var body: some View {
        ZStack {
            CameraPreview(previewLayer: model.camera.previewLayer)
                .ignoresSafeArea()

            if model.mode != .floor, model.showSkeleton, let pose = model.pose {
                SkeletonOverlay(pose: pose, trackedSide: model.metrics?.side)
                    .ignoresSafeArea()
            }

            // Assombrit l'image pour la lisibilité du compteur.
            Color.black.opacity(model.restRemaining != nil ? 0.6 : 0.25)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 12) {
                HStack {
                    Text(model.mode.label)
                        .font(.subheadline.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                    Spacer()
                    Button(action: onFinish) {
                        Label("Terminer", systemImage: "checkmark")
                            .font(.headline)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.orange, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                statusBanner
                if model.mode == .form, model.formWaiting, !model.formChecklist.isEmpty {
                    FormChecklistView(checks: model.formChecklist)
                } else if let calibration = model.calibration {
                    CalibrationChip(state: calibration)
                }
                Spacer()
                if model.guided != nil {
                    guidedPanel
                } else {
                    freeCounter
                }
                Spacer()
                feedbackBanner
                controls
            }
            .padding()

            HStack {
                Spacer()
                DepthGauge(progress: model.depth ?? 0, active: model.personVisible)
                    .frame(width: 22, height: 260)
                    .padding(.trailing, 12)
            }

            if model.showDebug {
                VStack {
                    Spacer().frame(height: 120)
                    HStack {
                        DebugPanel(model: model)
                        Spacer()
                    }
                    Spacer()
                }
                .padding()
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            model.start()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            model.stop()
        }
    }

    private var statusBanner: some View {
        Text(model.statusMessage)
            .font(.headline)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background((model.personVisible ? Color.green : Color.gray).opacity(0.85), in: Capsule())
            .animation(.easeInOut(duration: 0.2), value: model.personVisible)
    }

    // MARK: - Séance libre

    private var freeCounter: some View {
        VStack(spacing: 4) {
            BigNumber(value: model.count)
            if model.mode == .form { formStats }
        }
    }

    @ViewBuilder
    private var formStats: some View {
        HStack(spacing: 16) {
            if model.rejectedCount > 0 {
                Label("\(model.rejectedCount) non comptée\(model.rejectedCount > 1 ? "s" : "")", systemImage: "xmark.circle.fill")
                    .foregroundStyle(.red)
            }
            if let score = model.averageFormScore {
                Label("Forme \(score)", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
            }
        }
        .font(.title3.bold())
    }

    // MARK: - Séance guidée

    @ViewBuilder
    private var guidedPanel: some View {
        if let g = model.guided {
            if g.isFinished {
                VStack(spacing: 8) {
                    Text("Séance terminée !")
                        .font(.largeTitle.bold())
                    Text(g.setReps.map(String.init).joined(separator: " · "))
                        .font(.title2.monospacedDigit())
                }
            } else if let remaining = model.restRemaining {
                VStack(spacing: 10) {
                    Text("Repos")
                        .font(.title.bold())
                        .foregroundStyle(.secondary)
                    Text("\(remaining)")
                        .font(.system(size: 140, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.default, value: remaining)
                    if let next = g.plan.sets[safe: g.setIndex + 1] {
                        Text(next.isMax ? "Ensuite : dernière série, au moins \(next.target)" : "Ensuite : série \(g.setIndex + 2), \(next.target) pompes")
                            .font(.headline)
                    }
                    Button("Passer le repos") { model.skipRest() }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                }
            } else if let set = g.currentSet {
                VStack(spacing: 6) {
                    Text(g.plan.isTest ? "Test : le maximum" : "Série \(g.setIndex + 1) / \(g.plan.sets.count)")
                        .font(.title2.bold())
                    BigNumber(value: g.currentCount)
                    if !g.plan.isTest {
                        Text(set.isMax ? "au moins \(set.target), puis le maximum" : "objectif \(set.target)")
                            .font(.title3.bold())
                            .foregroundStyle(g.currentCount >= set.target ? .green : .white)
                    }
                    SetDots(plan: g.plan, done: g.setReps, current: g.setIndex)
                    if model.mode == .form { formStats }
                    Button("Série terminée") { model.endSet() }
                        .buttonStyle(.bordered)
                        .tint(.white)
                }
            }
        }
    }

    @ViewBuilder
    private var feedbackBanner: some View {
        if let feedback = model.feedback {
            Label(feedback, systemImage: "exclamationmark.triangle.fill")
                .font(.title3.bold())
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.orange.opacity(0.9), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var controls: some View {
        HStack(spacing: 14) {
            ControlButton(systemImage: "arrow.counterclockwise", label: "Remettre à zéro") { model.reset() }
            ControlButton(systemImage: "arrow.triangle.2.circlepath.camera", label: "Changer de caméra") { model.switchCamera() }
            ControlButton(
                systemImage: model.voiceEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill",
                label: model.voiceEnabled ? "Couper la voix" : "Activer la voix"
            ) { model.voiceEnabled.toggle() }
            if model.mode != .floor {
                ControlButton(
                    systemImage: model.showSkeleton ? "figure.stand" : "eye.slash",
                    label: "Squelette"
                ) { model.showSkeleton.toggle() }
            }
            ControlButton(systemImage: "ladybug", label: "Infos de débogage") { model.showDebug.toggle() }
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

private struct BigNumber: View {
    let value: Int

    var body: some View {
        Text("\(value)")
            .font(.system(size: 180, weight: .heavy, design: .rounded))
            .monospacedDigit()
            .contentTransition(.numericText())
            .animation(.snappy, value: value)
            .foregroundStyle(.white)
            .shadow(radius: 8)
            .minimumScaleFactor(0.5)
            .lineLimit(1)
    }
}

/// Pastilles des séries : faites (avec le nombre), en cours, à venir.
private struct SetDots: View {
    let plan: PlannedSession
    let done: [Int]
    let current: Int

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(plan.sets.enumerated()), id: \.offset) { index, set in
                let reps = done[safe: index]
                Text(reps.map(String.init) ?? (set.isMax ? "\(set.target)+" : "\(set.target)"))
                    .font(.caption.bold().monospacedDigit())
                    .frame(minWidth: 34, minHeight: 28)
                    .background(
                        Capsule().fill(
                            reps.map { $0 >= set.target ? Color.green : Color.orange }
                                ?? (index == current ? Color.white.opacity(0.35) : Color.white.opacity(0.12))
                        )
                    )
            }
        }
    }
}

private struct ControlButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title2)
                .frame(width: 52, height: 52)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Jauge verticale : se remplit pendant la descente.
private struct DepthGauge: View {
    let progress: Double
    let active: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                Capsule().fill(.white.opacity(0.2))
                Capsule()
                    .fill(progress >= 0.9 ? Color.green : Color.white)
                    .frame(height: geo.size.height * progress)
            }
        }
        .opacity(active ? 1 : 0.4)
        .animation(.linear(duration: 0.05), value: progress)
        .accessibilityHidden(true)
    }
}

private struct DebugPanel: View {
    let model: WorkoutModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("img/s : \(Int(model.fps))  personnes : \(model.personCount)")
            Text("mode : \(model.mode.label)  phase : \(model.phaseLabel)")
            Text("rotation image : \(Int(model.rotationAngle))°  secours : \(model.turn.rawValue)")
            Text("haut (gravité) : \(model.up.map { String(format: "%.2f, %.2f", $0.x, $0.y) } ?? "à plat")")
            Text("signal : \(model.signal.map { "\(Int($0))" } ?? "–")  seuil : \(Int(model.threshold))")
            if model.mode == .form {
                Text("bras tendus calibré : \(Int(model.formUpAngle))°")
            }
            if let m = model.metrics {
                Text("coude \(Int(m.elbowAngle))°  incl. \(Int(m.bodyTilt))°  align. \(m.alignmentDeviation.map { "\(Int($0))°" } ?? "–")")
            }
            if let rep = model.lastRep {
                Text("dernière : \(rep.isValid ? "✓" : "✗") \(rep.formScore) pts \(rep.allFaults.map(\.rawValue).joined(separator: ","))")
            }
        }
        .font(.system(.caption, design: .monospaced))
        .padding(10)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Mode Technique : ce qu'il manque pour démarrer la série.
private struct FormChecklistView: View {
    let checks: [FormCheck]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(checks) { check in
                HStack(spacing: 8) {
                    Image(systemName: check.ok ? "checkmark.circle.fill" : (check.required ? "xmark.circle.fill" : "exclamationmark.circle.fill"))
                        .foregroundStyle(check.ok ? .green : (check.required ? .red : .yellow))
                    Text(check.label)
                    if let detail = check.detail {
                        Spacer(minLength: 8)
                        Text(detail)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Text("Tenez la position 1 s, bras tendus : la série démarre. Seul le côté face à l'iPhone est tracé en vert.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .font(.subheadline)
        .padding(12)
        .frame(maxWidth: 420, alignment: .leading)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
    }
}

/// État du calibrage automatique du comptage.
private struct CalibrationChip: View {
    let state: CalibrationState

    var body: some View {
        Group {
            switch state {
            case .learning(let done, let needed):
                Label("Calibrage : \(done)/\(needed) pompes", systemImage: "dial.medium")
            case .remembered:
                Label("Calibrage mémorisé", systemImage: "dial.medium.fill")
            case .calibrated:
                Label("Calibré", systemImage: "checkmark.seal.fill")
            }
        }
        .font(.caption.bold())
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
        .accessibilityHint("Le seuil de comptage s'adapte à l'amplitude de vos pompes.")
    }
}
