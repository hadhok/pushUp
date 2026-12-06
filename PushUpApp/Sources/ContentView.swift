import SwiftUI
import UIKit

struct ContentView: View {
    @State private var model = WorkoutModel()

    var body: some View {
        Group {
            switch model.access {
            case .granted:
                WorkoutView(model: model)
            case .unknown:
                PermissionView {
                    Task { await model.requestAccess() }
                }
            case .denied:
                DeniedView()
            }
        }
        .onAppear { model.refreshAccess() }
    }
}

private struct PermissionView: View {
    let onRequest: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 72))
                .foregroundStyle(.green)
            Text("Comptage par caméra")
                .font(.title.bold())
            Text("Posez l'iPhone de façon à voir votre tête et vos épaules, de profil ou de face. La caméra compte vos pompes.\n\nLes images sont analysées sur l'iPhone et ne sont jamais enregistrées.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Autoriser la caméra", action: onRequest)
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .controlSize(.large)
        }
        .padding(32)
    }
}

private struct DeniedView: View {
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "video.slash")
                .font(.system(size: 64))
                .foregroundStyle(.orange)
            Text("Accès à la caméra refusé")
                .font(.title2.bold())
            Text("Autorisez la caméra dans Réglages > PushUp pour compter vos pompes.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Ouvrir les Réglages") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(32)
    }
}
