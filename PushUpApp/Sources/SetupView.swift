import SwiftUI

/// « Où posez-vous l'iPhone ? » : remplace le choix du mode de détection.
/// Avant la première séance (avec « C'est parti »), ou depuis Profil (enregistré à chaque changement).
struct SetupView: View {
    /// Texte au-dessus du titre (« Séance du programme »…), avant une séance.
    var context: String?
    /// Avant une séance : appelé par « C'est parti ». nil depuis Profil.
    var onStart: (() -> Void)?
    var onCancel: (() -> Void)?

    @AppStorage(SettingsKey.placement) private var savedPlacement = ""
    @AppStorage(SettingsKey.formCheck) private var savedFormCheck = false
    @State private var placement: PhonePlacement = .stand
    @State private var formCheck = false
    @State private var loaded = false

    private var isBeforeWorkout: Bool { onStart != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if isBeforeWorkout {
                HStack {
                    Button("Annuler") { onCancel?() }
                        .tint(Color.accentOrange)
                    Spacer()
                    if let context {
                        Text(context)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Où posez-vous l'iPhone ?")
                    .font(.title.weight(.heavy))
                Text(isBeforeWorkout
                     ? "On s'en souvient : la prochaine fois, la séance démarre directement."
                     : "Utilisé pour toutes vos séances.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            ChoiceCard(selected: placement == .stand, action: { placement = .stand }) {
                PlacementRow(
                    kind: .stand,
                    title: "Debout, à 1 ou 2 m",
                    detail: "Contre un mur ou un objet, de profil ou de face. Le plus fiable."
                )
            }
            ChoiceCard(selected: placement == .floor, action: { placement = .floor }) {
                PlacementRow(
                    kind: .floor,
                    title: "À plat, sous votre tête",
                    detail: "Écran vers le haut. Pratique quand il n'y a pas de place."
                )
            }

            if placement == .stand {
                Toggle(isOn: $formCheck) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Ne compter que les pompes bien faites")
                            .font(.body.weight(.semibold))
                        Text("Vérifie la descente, les bras tendus et le gainage.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if formCheck {
                            Label("Posez l'iPhone sur le côté, à 2 m : il doit vous voir de profil, en entier. De face, le gainage ne se mesure pas.", systemImage: "arrow.left.and.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Color.accentOrange)
                                .padding(.top, 4)
                        }
                    }
                }
                .tint(Color.accentOrange)
                .card(padding: 16, radius: 18)
            }

            Spacer(minLength: 0)

            if let onStart {
                PrimaryButton(title: "C'est parti") {
                    save()
                    onStart()
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, isBeforeWorkout ? 16 : 8)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(.systemGroupedBackground))
        .animation(.default, value: placement)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            placement = PhonePlacement(rawValue: savedPlacement) ?? .stand
            formCheck = savedFormCheck
        }
        .onChange(of: placement) { _, _ in if !isBeforeWorkout { save() } }
        .onChange(of: formCheck) { _, _ in if !isBeforeWorkout { save() } }
        .navigationTitle(isBeforeWorkout ? "" : "Position de l'iPhone")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func save() {
        savedPlacement = placement.rawValue
        savedFormCheck = formCheck
    }
}

private struct PlacementRow: View {
    let kind: PhonePlacement
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 16) {
            PlacementIllustration(kind: kind)
                .frame(width: 86, height: 86)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Petit dessin : l'iPhone et la personne en position de pompe.
struct PlacementIllustration: View {
    let kind: PhonePlacement

    var body: some View {
        Canvas { context, size in
            let s = min(size.width, size.height) / 86
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * s, y: y * s) }
            let line = StrokeStyle(lineWidth: 2.5 * s, lineCap: .round, lineJoin: .round)
            let ink = GraphicsContext.Shading.color(.primary)

            var ground = Path()
            ground.move(to: p(4, 70))
            ground.addLine(to: p(82, 70))
            context.stroke(ground, with: .color(.secondary.opacity(0.5)), style: line)

            var body = Path()
            switch kind {
            case .stand:
                body.addRoundedRect(in: CGRect(origin: p(6, 20), size: CGSize(width: 18 * s, height: 34 * s)), cornerSize: CGSize(width: 4 * s, height: 4 * s))
                body.move(to: p(15, 54)); body.addLine(to: p(15, 62))
                body.move(to: p(8, 62)); body.addLine(to: p(22, 62))
                body.addEllipse(in: CGRect(origin: p(39, 35), size: CGSize(width: 10 * s, height: 10 * s)))
                body.move(to: p(48, 44)); body.addLine(to: p(76, 50))
                body.move(to: p(56, 46)); body.addLine(to: p(54, 62))
                body.move(to: p(74, 50)); body.addLine(to: p(78, 62))
            case .floor:
                body.addEllipse(in: CGRect(origin: p(25, 29), size: CGSize(width: 10 * s, height: 10 * s)))
                body.move(to: p(34, 38)); body.addLine(to: p(74, 44))
                body.move(to: p(42, 40)); body.addLine(to: p(40, 58))
                body.move(to: p(72, 44)); body.addLine(to: p(76, 58))
                body.addRoundedRect(in: CGRect(origin: p(20, 60), size: CGSize(width: 24 * s, height: 6 * s)), cornerSize: CGSize(width: 2 * s, height: 2 * s))
            }
            context.stroke(body, with: ink, style: line)
        }
        .accessibilityHidden(true)
    }
}
