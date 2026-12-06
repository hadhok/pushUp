import PushUpCore
import SwiftUI
import UIKit

/// Écran de séance : aperçu caméra, squelette, compteur géant. Aucune contrainte de technique.
struct WorkoutView: View {
    @Bindable var model: WorkoutModel
    /// Appelé quand l'utilisateur termine la séance.
    var onFinish: () -> Void

    var body: some View {
        ZStack {
            CameraPreview(previewLayer: model.camera.previewLayer)
                .ignoresSafeArea()

            if model.mode == .body, model.showSkeleton, let pose = model.pose {
                SkeletonOverlay(pose: pose, trackedSide: nil)
                    .ignoresSafeArea()
            }

            // Assombrit légèrement l'image pour la lisibilité du compteur.
            Color.black.opacity(0.25)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 12) {
                HStack {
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
                Spacer()
                counter
                Spacer()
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

    private var counter: some View {
        Text("\(model.count)")
            .font(.system(size: 180, weight: .heavy, design: .rounded))
            .monospacedDigit()
            .contentTransition(.numericText())
            .animation(.snappy, value: model.count)
            .foregroundStyle(.white)
            .shadow(radius: 8)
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
            ControlButton(systemImage: "ladybug", label: "Infos de débogage") { model.showDebug.toggle() }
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
            Text("rotation : \(model.turn.rawValue)")
            Text("phase : \(model.phase.rawValue)")
            Text("mode : \(model.mode.label)")
            Text("\(model.mode == .floor ? "distance visage" : "hauteur tête") : \(model.signal.map { "\(Int($0))" } ?? "–")")
            Text("seuil : \(Int(model.threshold)) px")
        }
        .font(.system(.caption, design: .monospaced))
        .padding(10)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
    }
}
