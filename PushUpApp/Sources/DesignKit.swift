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

// MARK: - Flammes et animations de réussite

// Flamme de série et petites animations de réussite.
// Règles : une animation à la fois (0,2 à 0,8 s), seulement pour un fait réel,
// rien de plus que le chiffre pendant l'effort, fondus simples si « Réduire les animations ».

// MARK: - Formes (dessinées dans un carré de 32 × 40)

private struct FlamePathShape: Shape {
    /// Points de départ puis triplets (contrôle 1, contrôle 2, arrivée) en coordonnées 32 × 40.
    let start: CGPoint
    let curves: [(CGPoint, CGPoint, CGPoint)]

    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 32, sy = rect.height / 40
        func p(_ q: CGPoint) -> CGPoint { CGPoint(x: rect.minX + q.x * sx, y: rect.minY + q.y * sy) }
        var path = Path()
        path.move(to: p(start))
        for (c1, c2, end) in curves { path.addCurve(to: p(end), control1: p(c1), control2: p(c2)) }
        path.closeSubpath()
        return path
    }
}

private func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

private enum FlameShapes {
    static let outer = FlamePathShape(start: pt(16, 2), curves: [
        (pt(18, 9), pt(27, 14), pt(27, 25)), (pt(27, 33), pt(22, 38), pt(16, 38)),
        (pt(10, 38), pt(5, 33), pt(5, 25)), (pt(5, 19), pt(9, 15), pt(11, 11)),
        (pt(12, 15), pt(14, 17), pt(16, 17)), (pt(15, 12), pt(14, 7), pt(16, 2)),
    ])
    static let inner = FlamePathShape(start: pt(16, 20), curves: [
        (pt(17, 24), pt(21, 26), pt(21, 30)), (pt(21, 34), pt(19, 36), pt(16, 36)),
        (pt(13, 36), pt(11, 34), pt(11, 30)), (pt(11, 27), pt(13, 25), pt(14, 23)),
        (pt(14.5, 25), pt(15.5, 26), pt(16, 26)), (pt(15.5, 24), pt(15.4, 22), pt(16, 20)),
    ])
    static let middle = FlamePathShape(start: pt(16, 12), curves: [
        (pt(18, 17), pt(24, 20), pt(24, 27)), (pt(24, 33), pt(20, 37), pt(16, 37)),
        (pt(12, 37), pt(8, 33), pt(8, 27)), (pt(8, 23), pt(11, 20), pt(12, 17)),
        (pt(13, 20), pt(14.5, 21), pt(16, 21)), (pt(15.2, 18), pt(15, 15), pt(16, 12)),
    ])
    static let core = FlamePathShape(start: pt(16, 22), curves: [
        (pt(17, 25), pt(20, 27), pt(20, 31)), (pt(20, 34), pt(18, 36), pt(16, 36)),
        (pt(14, 36), pt(12, 34), pt(12, 31)), (pt(12, 29), pt(13.5, 27), pt(14.5, 25.5)),
        (pt(15, 27), pt(15.5, 27.5), pt(16, 27.5)), (pt(15.6, 26), pt(15.5, 24), pt(16, 22)),
    ])
}

extension Color {
    static let flameAmber = Color(red: 0xFB / 255, green: 0xBF / 255, blue: 0x24 / 255)
}

// MARK: - Flamme de série

/// Allure de la flamme selon la série de jours.
enum FlameStage: Int, Comparable {
    case off, small, growing, glowing, blazing

    init(streak: Int) {
        switch streak {
        case ..<1: self = .off
        case 1...2: self = .small
        case 3...6: self = .growing
        case 7...29: self = .glowing
        default: self = .blazing
        }
    }

    static func < (a: FlameStage, b: FlameStage) -> Bool { a.rawValue < b.rawValue }
}

/// La flamme de série : éteinte à 0, cœur jaune dès 3 jours, halo dès 7, braises dès 30.
/// Elle vacille doucement ; immobile si `animated` est faux ou si « Réduire les animations » est actif.
struct FlameView: View {
    let streak: Int
    var height: CGFloat = 20
    var animated = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var stage: FlameStage { FlameStage(streak: streak) }
    private var moving: Bool { animated && !reduceMotion && stage != .off }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !moving)) { timeline in
            let t = moving ? timeline.date.timeIntervalSinceReferenceDate : 0
            flame(t)
        }
        .frame(width: height * 0.8 * (stage >= .glowing ? 1.4 : 1), height: height * (stage >= .glowing ? 1.15 : 1))
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func flame(_ t: Double) -> some View {
        let w = height * 0.8, h = height
        ZStack(alignment: .bottom) {
            if stage >= .glowing {
                Circle()
                    .fill(Color.softOrangeStrong)
                    .frame(width: h * 1.05, height: h * 1.05)
                    .opacity(0.45 + 0.15 * sin(t * 2))
                    .scaleEffect(1 + 0.04 * sin(t * 2))
            }
            if stage == .blazing {
                ForEach(0..<3, id: \.self) { i in
                    let period = 2.6
                    let phase = ((t + Double(i) * 0.9).truncatingRemainder(dividingBy: period)) / period
                    let lift = CGFloat(0.75 + 0.5 * phase) * h
                    let dx: CGFloat = [-0.25, 0.2, 0][i] * w
                    let dot = max(2, h * 0.07)
                    Circle()
                        .fill(i == 1 ? Color.flameAmber : Color.ringOrange)
                        .frame(width: dot, height: dot)
                        .offset(x: dx, y: -lift)
                        .opacity(phase < 0.2 ? phase * 5 : 1 - phase)
                }
            }
            layers(t)
                .frame(width: w, height: h)
        }
    }

    @ViewBuilder
    private func layers(_ t: Double) -> some View {
        let sway = moving ? sin(t * 2.3) : 0
        let flick = moving ? sin(t * 3.4 + 1) : 0
        switch stage {
        case .off:
            FlameShapes.outer.stroke(Color(.systemGray2), style: StrokeStyle(lineWidth: max(1, height / 14), lineJoin: .round))
        case .small:
            FlameShapes.outer.fill(Color.ringOrange)
                .scaleEffect(x: 1 + 0.02 * sway, y: 1 - 0.025 * sway, anchor: .bottom)
                .rotationEffect(.degrees(1.5 * flick), anchor: .bottom)
        case .growing, .glowing:
            ZStack {
                FlameShapes.outer.fill(Color.ringOrange)
                    .scaleEffect(x: 1 + 0.02 * sway, y: 1 - 0.025 * sway, anchor: .bottom)
                    .rotationEffect(.degrees(1.5 * flick), anchor: .bottom)
                FlameShapes.inner.fill(Color.flameAmber)
                    .scaleEffect(x: 1 - 0.04 * flick, y: 1 + 0.05 * flick, anchor: .bottom)
            }
        case .blazing:
            ZStack {
                FlameShapes.outer.fill(Color.accentOrange)
                    .scaleEffect(x: 1 + 0.02 * sway, y: 1 - 0.025 * sway, anchor: .bottom)
                    .rotationEffect(.degrees(1.5 * flick), anchor: .bottom)
                FlameShapes.middle.fill(Color.ringOrange)
                    .scaleEffect(x: 1 - 0.03 * flick, y: 1 + 0.04 * flick, anchor: .bottom)
                FlameShapes.core.fill(Color.flameAmber)
                    .scaleEffect(x: 1 + 0.04 * sway, y: 1 - 0.04 * sway, anchor: .bottom)
            }
        }
    }
}

/// Petite flamme d'une seule couleur (jours réussis de la semaine).
struct FlameGlyph: View {
    var color: Color = .white
    var height: CGFloat = 13

    var body: some View {
        FlameShapes.outer.fill(color)
            .frame(width: height * 0.8, height: height)
            .accessibilityHidden(true)
    }
}

// MARK: - Animations ponctuelles

/// Apparition avec un petit rebond, rejouée à chaque changement de `trigger`.
struct PopIn: ViewModifier {
    let trigger: Int
    var delay: Double = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.keyframeAnimator(initialValue: 1.0, trigger: trigger) { view, scale in
                view.scaleEffect(scale, anchor: .bottom)
            } keyframes: { _ in
                LinearKeyframe(0.0, duration: 0.001)
                LinearKeyframe(0.0, duration: max(delay, 0.001))
                SpringKeyframe(1.15, duration: 0.25, spring: .snappy)
                SpringKeyframe(1.0, duration: 0.25, spring: .bouncy)
            }
        }
    }
}

/// Petit rebond (le chiffre qui augmente).
struct Bump: ViewModifier {
    let trigger: Int
    var scale: CGFloat = 1.08

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.keyframeAnimator(initialValue: CGFloat(1), trigger: trigger) { view, s in
                view.scaleEffect(s)
            } keyframes: { _ in
                SpringKeyframe(scale, duration: 0.1, spring: .snappy)
                SpringKeyframe(1, duration: 0.18, spring: .smooth)
            }
        }
    }
}

/// Six étincelles qui partent une fois du centre (objectif atteint).
struct SparkBurst: View {
    let trigger: Int
    var radius: CGFloat = 70

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Spark { var distance: CGFloat = 0; var opacity: Double = 0 }

    var body: some View {
        if !reduceMotion {
            ZStack {
                ForEach(0..<6, id: \.self) { i in
                    let angle = Double(i) * .pi / 3 - .pi / 2
                    Circle()
                        .fill(i.isMultiple(of: 2) ? Color.ringOrange : Color.flameAmber)
                        .frame(width: 6, height: 6)
                        .keyframeAnimator(initialValue: Spark(), trigger: trigger) { view, s in
                            view
                                .offset(x: cos(angle) * s.distance, y: sin(angle) * s.distance)
                                .opacity(s.opacity)
                                .scaleEffect(1 - s.distance / radius * 0.6)
                        } keyframes: { _ in
                            KeyframeTrack(\.distance) {
                                LinearKeyframe(0, duration: 0.05)
                                CubicKeyframe(radius, duration: 0.65)
                            }
                            KeyframeTrack(\.opacity) {
                                LinearKeyframe(1, duration: 0.12)
                                LinearKeyframe(1, duration: 0.2)
                                LinearKeyframe(0, duration: 0.38)
                            }
                        }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// Flamme qui passe une fois au-dessus du chiffre (toutes les 10 pompes).
struct FlameFlick: View {
    let trigger: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct FlickValues { var scale: CGFloat = 0; var opacity: Double = 0; var lift: CGFloat = 0 }

    var body: some View {
        if !reduceMotion {
            FlameView(streak: 3, height: 34, animated: false)
                .keyframeAnimator(initialValue: FlickValues(), trigger: trigger) { view, s in
                    view.scaleEffect(s.scale, anchor: .bottom).opacity(s.opacity).offset(y: -s.lift)
                } keyframes: { _ in
                    KeyframeTrack(\.scale) {
                        SpringKeyframe(1.1, duration: 0.25, spring: .snappy)
                        SpringKeyframe(1, duration: 0.45)
                        LinearKeyframe(1, duration: 0.3)
                    }
                    KeyframeTrack(\.opacity) {
                        LinearKeyframe(1, duration: 0.2)
                        LinearKeyframe(1, duration: 0.5)
                        LinearKeyframe(0, duration: 0.3)
                    }
                    KeyframeTrack(\.lift) {
                        LinearKeyframe(0, duration: 0.7)
                        LinearKeyframe(10, duration: 0.3)
                    }
                }
                .allowsHitTesting(false)
        }
    }
}

/// Coche qui se dessine une fois (série terminée).
struct DrawnCheck: View {
    var size: CGFloat = 64

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0

    var body: some View {
        ZStack {
            Circle().fill(Color.ringOrange)
            CheckShape()
                .trim(from: 0, to: progress)
                .stroke(.white, style: StrokeStyle(lineWidth: size / 12, lineCap: .round, lineJoin: .round))
                .padding(size * 0.26)
        }
        .frame(width: size, height: size)
        .onAppear {
            if reduceMotion {
                progress = 1
            } else {
                withAnimation(.easeOut(duration: 0.45).delay(0.1)) { progress = 1 }
            }
        }
        .accessibilityHidden(true)
    }

    private struct CheckShape: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: rect.minX, y: rect.midY + rect.height * 0.02))
            p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.maxY - rect.height * 0.12))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.12))
            return p
        }
    }
}

/// Apparition en fondu et légère montée, décalée (cartes du bilan).
struct RiseIn: ViewModifier {
    var delay: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 12)
            .onAppear {
                withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .easeOut(duration: 0.4).delay(delay)) { shown = true }
            }
    }
}

/// Un seul reflet qui traverse la carte (nouveau badge).
struct ShineOnce: ViewModifier {
    var delay: Double
    var radius: CGFloat = 18

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var x: CGFloat = -0.3

    func body(content: Content) -> some View {
        content.overlay {
            if !reduceMotion {
                GeometryReader { geo in
                    Rectangle()
                        .fill(Color.softOrange.opacity(0.8))
                        .frame(width: 60)
                        .rotationEffect(.degrees(20))
                        .offset(x: x * geo.size.width)
                }
                .allowsHitTesting(false)
                .onAppear {
                    withAnimation(.easeInOut(duration: 0.9).delay(delay)) { x = 1.3 }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: radius))
    }
}

extension View {
    func popIn(trigger: Int, delay: Double = 0) -> some View { modifier(PopIn(trigger: trigger, delay: delay)) }
    func bump(trigger: Int, scale: CGFloat = 1.08) -> some View { modifier(Bump(trigger: trigger, scale: scale)) }
    func riseIn(delay: Double) -> some View { modifier(RiseIn(delay: delay)) }
    func shineOnce(delay: Double, radius: CGFloat = 18) -> some View { modifier(ShineOnce(delay: delay, radius: radius)) }
}
