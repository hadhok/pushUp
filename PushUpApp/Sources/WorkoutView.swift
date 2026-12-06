import PushUpCore
import SwiftUI
import UIKit

/// Écran de séance (§4.2) : aperçu caméra, squelette, compteur géant, jauge d'amplitude, corrections.
struct WorkoutView: View {
    @Bindable var model: WorkoutModel

    var body: some View {
        ZStack {
            CameraPreview(previewLayer: model.camera.previewLayer)
                .ignoresSafeArea()

            if model.showSkeleton, let pose = model.pose {
                SkeletonOverlay(pose: pose, trackedSide: model.metrics?.side)
                    .ignoresSafeArea()
            }

            // Assombrit légèrement l'image pour la lisibilité du compteur.
            Color.black.opacity(0.25)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 12) {
                statusBanner
                Spacer()
                counter
                Spacer()
                feedbackBanner
                controls
            }
            .padding()

            HStack {
                Spacer()
                DepthGauge(progress: model.depth ?? 0, active: model.phase != .waiting)
                    .frame(width: 22, height: 260)
                    .padding(.trailing, 12)
            }

            if model.showDebug {
                VStack {
                    Spacer().frame(height: 70)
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
        Text(model.status.message)
            .font(.headline)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(statusColor.opacity(0.85), in: Capsule())
            .animation(.easeInOut(duration: 0.2), value: model.status)
    }

    private var statusColor: Color {
        switch model.status {
        case .active: .green
        case .getReady: .blue
        case .paused, .multiplePeople: .orange
        case .noPerson, .notInPosition: .gray
        }
    }

    private var counter: some View {
        VStack(spacing: 4) {
            Text("\(model.validCount)")
                .font(.system(size: 180, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.snappy, value: model.validCount)
                .foregroundStyle(.white)
                .shadow(radius: 8)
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
    }

    @ViewBuilder
    private var feedbackBanner: some View {
        if let feedback = model.feedback {
            Label(feedback, systemImage: "exclamationmark.triangle.fill")
                .font(.title3.bold())
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.orange.opacity(0.9), in: RoundedRectangle(cornerRadius: 12))
                .transition(.opacity)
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
            ControlButton(
                systemImage: model.showSkeleton ? "figure.stand" : "eye.slash",
                label: "Squelette"
            ) { model.showSkeleton.toggle() }
            Menu {
                Picker("Sévérité", selection: $model.strictness) {
                    ForEach(Strictness.allCases, id: \.self) { s in
                        Text(s.label).tag(s)
                    }
                }
                Toggle("Infos de débogage", isOn: $model.showDebug)
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.title2)
                    .frame(width: 52, height: 52)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("Réglages")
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

/// Jauge verticale : se remplit pendant la descente, verte quand la profondeur est atteinte.
private struct DepthGauge: View {
    let progress: Double
    let active: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                Capsule().fill(.white.opacity(0.2))
                Capsule()
                    .fill(progress >= 1 ? Color.green : Color.white)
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
            Text("phase : \(model.phase.rawValue)")
            if let m = model.metrics {
                Text("côté : \(m.side.rawValue)")
                Text("coude : \(Int(m.elbowAngle))°")
                Text("alignement : \(m.alignmentDeviation.map { "\(Int($0))°" } ?? "–")")
                Text("inclinaison : \(Int(m.bodyTilt))°")
                Text("genou : \(m.kneeAngle.map { "\(Int($0))°" } ?? "–")")
            } else {
                Text("aucune mesure")
            }
            if let rep = model.lastRep {
                Text("dernière : \(rep.isValid ? "✓" : "✗") \(rep.formScore) pts, \(String(format: "%.2f", rep.duration)) s, min \(Int(rep.minElbowAngle))°")
                if !rep.allFaults.isEmpty {
                    Text("défauts : \(rep.allFaults.map(\.rawValue).joined(separator: ", "))")
                }
            }
        }
        .font(.system(.caption, design: .monospaced))
        .padding(10)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
    }
}
