import PushUpCore
import SwiftUI
import UIKit

/// Lancement d'une séance : position de l'iPhone (la première fois seulement), puis la séance.
struct WorkoutFlowView: View {
    let plan: PlannedSession?
    let onFinish: (WorkoutResult) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var ready = WorkoutPreferences.placement != nil

    var body: some View {
        if ready {
            WorkoutSessionView(mode: WorkoutPreferences.mode, plan: plan, onFinish: onFinish)
        } else {
            SetupView(
                context: plan == nil ? "Séance libre" : "Séance du programme",
                onStart: { ready = true },
                onCancel: { dismiss() }
            )
        }
    }
}

/// Séance en plein écran : demande l'accès à la caméra si besoin, puis affiche l'écran de comptage.
struct WorkoutSessionView: View {
    /// Appelé à la fin avec le résultat de la séance.
    let onFinish: (WorkoutResult) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var model: WorkoutModel
    @State private var didFinish = false

    init(mode: DetectionMode, plan: PlannedSession? = nil, onFinish: @escaping (WorkoutResult) -> Void) {
        self.onFinish = onFinish
        _model = State(initialValue: WorkoutModel(mode: mode, plan: plan))
    }

    var body: some View {
        Group {
            switch model.access {
            case .granted:
                WorkoutView(model: model, onFinish: { finish() }, onCancel: {
                    guard !didFinish else { return }
                    didFinish = true
                    model.stop()
                    dismiss()
                })
            case .unknown:
                PermissionView(onRequest: { Task { await model.requestAccess() } }, onClose: { dismiss() })
            case .denied:
                DeniedView(onClose: { dismiss() })
            }
        }
        .onAppear { model.refreshAccess() }
        .onChange(of: model.isGuidedFinished) { _, finished in
            // Fin automatique d'une séance guidée, après l'annonce vocale.
            if finished {
                Task {
                    try? await Task.sleep(for: .seconds(2.5))
                    finish()
                }
            }
        }
    }

    private func finish() {
        guard !didFinish else { return }
        didFinish = true
        let result = WorkoutResult(
            count: model.guided != nil ? model.setReps.reduce(0, +) : model.count,
            startedAt: model.startDate,
            duration: Date().timeIntervalSince(model.startDate),
            setReps: model.setReps,
            reps: model.repLog,
            mode: model.mode
        )
        model.stop()
        dismiss()
        onFinish(result)
    }
}

private struct PermissionView: View {
    let onRequest: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            HStack {
                Spacer()
                Button("Fermer", action: onClose)
            }
            Spacer()
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 72))
                .foregroundStyle(.orange)
            Text("Comptage par caméra")
                .font(.title.bold())
            Text("Posez l'iPhone de façon à voir votre tête et vos épaules, de profil ou de face. La caméra compte vos pompes.\n\nLes images sont analysées sur l'iPhone et ne sont jamais enregistrées.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Autoriser la caméra", action: onRequest)
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.large)
            Spacer()
        }
        .padding(32)
    }
}

private struct DeniedView: View {
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Spacer()
                Button("Fermer", action: onClose)
            }
            Spacer()
            Image(systemName: "video.slash")
                .font(.system(size: 64))
                .foregroundStyle(.orange)
            Text("Accès à la caméra refusé")
                .font(.title2.bold())
            Text("Autorisez la caméra dans Réglages > PushUp pour compter vos pompes, ou ajoutez vos séances à la main avec le bouton +.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Ouvrir les Réglages") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
            Spacer()
        }
        .padding(32)
    }
}
