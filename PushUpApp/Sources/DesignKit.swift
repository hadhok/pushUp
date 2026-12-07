import SwiftUI

/// Couleurs et composants communs de l'interface (maquette de décembre 2026).
extension Color {
    /// Orange des boutons et du texte d'accent (texte blanc lisible dessus).
    static let accentOrange = Color(red: 0xC2 / 255, green: 0x41 / 255, blue: 0x0C / 255)
    /// Orange vif des anneaux, barres et graphiques.
    static let ringOrange = Color(red: 0xF9 / 255, green: 0x73 / 255, blue: 0x16 / 255)
    /// Fond orange pâle (cases des séries, sélection).
    static let softOrange = Color(red: 0xFF / 255, green: 0xF1 / 255, blue: 0xE6 / 255)
    static let softOrangeStrong = Color(red: 0xFD / 255, green: 0xD9 / 255, blue: 0xBF / 255)
}

/// Le bouton principal d'un écran (un seul par écran).
struct PrimaryButton: View {
    let title: String
    var systemImage: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(.title3.bold())
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Color.accentOrange, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}

/// Carte blanche sur fond groupé.
struct CardBackground: ViewModifier {
    var padding: CGFloat = 20
    var radius: CGFloat = 24

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: radius))
    }
}

extension View {
    func card(padding: CGFloat = 20, radius: CGFloat = 24) -> some View {
        modifier(CardBackground(padding: padding, radius: radius))
    }
}

/// Petit titre en capitales au-dessus d'un bloc.
struct Eyebrow: View {
    let text: String
    var color: Color = .accentOrange

    var body: some View {
        Text(text.uppercased())
            .font(.footnote.weight(.bold))
            .tracking(0.6)
            .foregroundStyle(color)
    }
}

/// Anneau de progression (déborde en un second tour plus clair au-delà de 100 %).
struct ProgressRing<Content: View>: View {
    let progress: Double
    var lineWidth: CGFloat = 16
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack {
            Circle().stroke(Color.ringOrange.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(Color.ringOrange, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if progress > 1 {
                Circle()
                    .trim(from: 0, to: min(progress - 1, 1))
                    .stroke(Color.yellow.opacity(0.8), style: StrokeStyle(lineWidth: lineWidth * 0.45, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            content()
        }
    }
}

/// Choix sélectionnable en pleine largeur (cartes de l'installation et du premier lancement).
struct ChoiceCard<Content: View>: View {
    let selected: Bool
    let action: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        Button(action: action) {
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .strokeBorder(selected ? Color.accentOrange : .clear, lineWidth: 3)
                )
                .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Barre de progression en segments (séries d'une séance, étapes du premier lancement).
struct SegmentBar: View {
    let count: Int
    let filled: Int
    var current: Int?
    var height: CGFloat = 6
    var filledColor: Color = .green
    var emptyColor: Color = .white.opacity(0.25)
    var currentColor: Color = .white

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(i < filled ? filledColor : i == current ? currentColor : emptyColor)
                    .frame(height: height)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Durée de repos lisible : « 1 min », « 1 min 30 », « 45 s ».
func restText(_ seconds: Int) -> String {
    if seconds < 60 { return "\(seconds) s" }
    let m = seconds / 60
    let s = seconds % 60
    return s == 0 ? "\(m) min" : "\(m) min \(s)"
}
