import SwiftUI
import UIKit

/// Séance en plein écran : demande l'accès à la caméra si besoin, puis affiche l'écran de comptage.
struct WorkoutSessionView: View {
    /// Appelé à la fin avec (nombre de pompes, début, durée).
    let onFinish: (Int, Date, TimeInterval) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var model: WorkoutModel

    init(mode: DetectionMode, onFinish: @escaping (Int, Date, TimeInterval) -> Void) {
        self.onFinish = onFinish
        _model = State(initialValue: WorkoutModel(mode: mode))
    }

    var body: some View {
        Group {
            switch model.access {
            case .granted:
                WorkoutView(model: model) {
                    finish()
                }
            case .unknown:
                PermissionView(onRequest: { Task { await model.requestAccess() } }, onClose: { dismiss() })
            case .denied:
                DeniedView(onClose: { dismiss() })
            }
        }
        .onAppear { model.refreshAccess() }
    }

    private func finish() {
        let duration = Date().timeIntervalSince(model.startDate)
        let count = model.count
        let start = model.startDate
        dismiss()
        onFinish(count, start, duration)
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
