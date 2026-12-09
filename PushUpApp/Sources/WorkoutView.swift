import PushUpCore
import SwiftUI
import UIKit

/// Écran de séance : le chiffre, une phrase d'état, deux boutons (maquette de décembre 2026).
/// Les réglages secondaires (caméra, voix, squelette) sont dans le menu « … ».
struct WorkoutView: View {
    @Bindable var model: WorkoutModel
    /// Appelé quand l'utilisateur termine la séance.
    var onFinish: () -> Void
    /// Abandon sans rien enregistrer.
    var onCancel: () -> Void = {}
    @State private var confirmStop = false

    @AppStorage(SettingsKey.showDebugTools) private var showDebugTools = false

    private var isResting: Bool { model.restRemaining != nil }

    var body: some View {
        ZStack {
            CameraPreview(previewLayer: model.camera.previewLayer)
                .ignoresSafeArea()

            if model.mode != .floor, model.showSkeleton, let pose = model.pose {
                SkeletonOverlay(pose: pose, trackedSide: model.metrics?.side)
                    .ignoresSafeArea()
            }

            // Assombrit l'image pour la lisibilité du compteur.
            Color.black.opacity(isResting ? 0.65 : 0.3)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 14) {
                topBar
                statusPill
                if model.mode == .form, model.formWaiting, !model.formChecklist.isEmpty {
                    FormChecklistView(checks: model.formChecklist)
                }
                Spacer(minLength: 0)
                center
                Spacer(minLength: 0)
                feedbackBanner
                bottomBar
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 12)

            if model.showDebug {
                VStack {
                    Spacer().frame(height: 140)
                    HStack {
                        DebugPanel(model: model)
                        Spacer()
                    }
                    Spacer()
                }
                .padding()
                .allowsHitTesting(false)
            }
        }
        .foregroundStyle(.white)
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

    // MARK: - Haut : titre, séries, Terminer

    private var topBar: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.headline)
                if let g = model.guided, !g.plan.isTest {
                    SegmentBar(
                        count: g.plan.sets.count,
                        filled: g.isFinished ? g.plan.sets.count : g.setIndex + (isResting ? 1 : 0),
                        current: g.isFinished || isResting ? nil : g.setIndex
                    )
                    .frame(width: CGFloat(g.plan.sets.count) * 40)
                }
            }
            Spacer()
            if let g = model.guided {
                Button {
                    if g.isFinished { onFinish() } else { confirmStop = true }
                } label: {
                    Text("Terminer")
                        .font(.body.weight(.semibold))
                        .padding(.horizontal, 18)
                        .frame(height: 40)
                        .background(.white.opacity(0.16), in: Capsule())
                }
                .buttonStyle(.plain)
                .confirmationDialog("Arrêter la séance ?", isPresented: $confirmStop, titleVisibility: .visible) {
                    Button("Enregistrer les séries faites") { onFinish() }
                    Button("Abandonner sans enregistrer", role: .destructive) { onCancel() }
                    Button("Continuer la séance", role: .cancel) {}
                } message: {
                    Text(g.plan.isMini ? "La mini-série n'est pas terminée."
                         : "Séance incomplète : si vous l'enregistrez, le programme la compte comme une séance pas tout à fait réussie.")
                }
            }
        }
    }

    private var title: String {
        guard let g = model.guided else { return model.mode == .form ? "Séance libre · bien faites" : "Séance libre" }
        if g.plan.isTest { return "Test : le maximum d'affilée" }
        if g.plan.isMini { return g.isFinished ? "Mini-série faite" : "Mini-série · sans forcer" }
        if g.plan.isTaper && !g.isFinished { return "Séance légère · série \(g.setIndex + 1) sur \(g.plan.sets.count)" }
        if g.isFinished { return "Séance terminée" }
        let n = g.plan.sets.count
        return isResting ? "Série \(g.setIndex + 1) sur \(n) · faite" : "Série \(g.setIndex + 1) sur \(n)"
    }

    // MARK: - État

    private var statusPill: some View {
        let ok = model.personVisible || isResting
        return HStack(spacing: 8) {
            Circle()
                .fill(ok ? Color.green : Color.gray)
                .frame(width: 10, height: 10)
            Text(statusText)
                .font(.subheadline.weight(.semibold))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background((ok ? Color.green : Color.gray).opacity(0.25), in: Capsule())
        .animation(.easeInOut(duration: 0.2), value: ok)
    }

    private var statusText: String {
        if isResting { return "Respirez, ça repart tout seul" }
        if model.mode == .form { return model.formStatus.message }
        if model.personVisible { return "Je vous vois · continuez" }
        return model.statusMessage
    }

    // MARK: - Centre : le chiffre ou le repos

    @ViewBuilder
    private var center: some View {
        if let c = model.countdown {
            VStack(spacing: 4) {
                Text("\(c)")
                    .font(.system(size: 168, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy, value: c)
                    .foregroundStyle(Color.ringOrange)
                    .shadow(radius: 8)
                    .bump(trigger: c, scale: 1.12)
                    .sensoryFeedback(.impact(weight: .light), trigger: c)
                Text("Mettez-vous en place")
                    .font(.title3.bold())
                    .foregroundStyle(.white.opacity(0.85))
            }
        } else if let g = model.guided {
            if g.isFinished {
                VStack(spacing: 8) {
                    DrawnCheck(size: 88)
                    Text("Bravo !")
                        .font(.largeTitle.bold())
                    Text(g.setReps.map(String.init).joined(separator: " · "))
                        .font(.title2.monospacedDigit())
                }
            } else if let remaining = model.restRemaining {
                VStack(spacing: 6) {
                    DrawnCheck(size: 44)
                        .id(g.setIndex)
                    Text("Repos")
                        .font(.title3.bold())
                        .foregroundStyle(.white.opacity(0.8))
                    Text(String(format: "%d:%02d", remaining / 60, remaining % 60))
                        .font(.system(size: 120, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.default, value: remaining)
                    if let next = g.plan.sets[safe: g.setIndex + 1] {
                        Text(next.isMax
                             ? "Ensuite : dernière série, au moins \(next.target) puis le maximum"
                             : "Ensuite : série \(g.setIndex + 2), \(next.target) pompes")
                            .font(.headline)
                            .foregroundStyle(.white.opacity(0.8))
                            .multilineTextAlignment(.center)
                    }
                }
            } else if let set = g.currentSet {
                VStack(spacing: 4) {
                    BigNumber(value: g.currentCount)
                    Text(g.plan.isTest ? "le plus possible, sans pause" : set.isMax ? "au moins \(set.target), puis le maximum" : "objectif \(set.target)")
                        .font(.title3.bold())
                        .foregroundStyle(!g.plan.isTest && g.currentCount >= set.target ? Color.green : .white.opacity(0.8))
                    if model.mode == .form { formStats }
                }
            }
        } else {
            VStack(spacing: 4) {
                BigNumber(value: model.count)
                Text(model.count > 1 ? "pompes" : "pompe")
                    .font(.title3.bold())
                    .foregroundStyle(.white.opacity(0.8))
                if model.mode == .form { formStats }
            }
        }
    }

    @ViewBuilder
    private var formStats: some View {
        if model.rejectedCount > 0 {
            Label("\(model.rejectedCount) non comptée\(model.rejectedCount > 1 ? "s" : "")", systemImage: "xmark.circle.fill")
                .font(.headline)
                .foregroundStyle(.red)
        }
    }

    @ViewBuilder
    private var feedbackBanner: some View {
        if let feedback = model.feedback {
            Label(feedback, systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.accentOrange, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    // MARK: - Bas : « … » et le bouton principal

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Menu {
                Button("Recommencer à zéro", systemImage: "arrow.counterclockwise") { model.reset() }
                Button("Changer de caméra", systemImage: "arrow.triangle.2.circlepath.camera") { model.switchCamera() }
                Button(model.voiceEnabled ? "Couper la voix" : "Activer la voix",
                       systemImage: model.voiceEnabled ? "speaker.slash" : "speaker.wave.2") { model.voiceEnabled.toggle() }
                if model.mode != .floor {
                    Button(model.showSkeleton ? "Masquer le squelette" : "Afficher le squelette", systemImage: "figure.stand") {
                        model.showSkeleton.toggle()
                    }
                }
                if showDebugTools {
                    Button(model.showDebug ? "Masquer le débogage" : "Infos de débogage", systemImage: "ladybug") { model.showDebug.toggle() }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.title2.weight(.bold))
                    .frame(width: 56, height: 56)
                    .background(.white.opacity(0.16), in: Circle())
            }
            .accessibilityLabel("Plus d'options")

            Button(action: mainAction) {
                Text(mainLabel)
                    .font(.title3.bold())
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)
        }
    }

    private var mainLabel: String {
        guard let g = model.guided else { return "Terminer" }
        if g.isFinished { return "Voir le bilan" }
        if isResting { return "Passer le repos" }
        return g.plan.isTest || g.plan.isMini ? "J'ai fini" : "Série terminée"
    }

    private func mainAction() {
        guard let g = model.guided, !g.isFinished else { return onFinish() }
        if isResting { model.skipRest() } else { model.endSet() }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

/// Le chiffre : il rebondit à chaque pompe (avec un petit « tic »), une flamme passe toutes les 10.
private struct BigNumber: View {
    let value: Int
    @State private var milestone = 0

    var body: some View {
        Text("\(value)")
            .font(.system(size: 168, weight: .heavy, design: .rounded))
            .monospacedDigit()
            .contentTransition(.numericText())
            .animation(.snappy, value: value)
            .shadow(radius: 8)
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .bump(trigger: value)
            .overlay(alignment: .topTrailing) {
                FlameFlick(trigger: milestone)
                    .offset(x: 20, y: 4)
            }
            .onChange(of: value) { old, new in
                if new > old, new > 0, new.isMultiple(of: 10) { milestone += 1 }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: value) { old, new in new > old }
    }
}

private struct DebugPanel: View {
    let model: WorkoutModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let calibration = model.calibration { CalibrationChip(state: calibration) }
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
            Text("Tenez la position 1 s, bras tendus : la série démarre.")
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
