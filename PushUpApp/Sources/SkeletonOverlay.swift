import PushUpCore
import SwiftUI

/// Squelette superposé à l'aperçu caméra. L'aperçu est en « aspect fill » : on applique la même mise à l'échelle.
struct SkeletonOverlay: View {
    let pose: PoseFrame
    /// Côté utilisé pour les mesures, dessiné en évidence.
    let trackedSide: BodySide?
    var minConfidence = 0.3

    private static let bones: [(Joint, Joint)] = [
        (.leftShoulder, .rightShoulder), (.leftHip, .rightHip),
        (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist),
        (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist),
        (.leftShoulder, .leftHip), (.rightShoulder, .rightHip),
        (.leftHip, .leftKnee), (.leftKnee, .leftAnkle),
        (.rightHip, .rightKnee), (.rightKnee, .rightAnkle),
    ]

    var body: some View {
        Canvas { context, size in
            let iw = pose.imageWidth
            let ih = pose.imageHeight
            guard iw > 0, ih > 0 else { return }
            let scale = max(size.width / iw, size.height / ih)
            let dx = (size.width - iw * scale) / 2
            let dy = (size.height - ih * scale) / 2

            func point(_ joint: Joint) -> CGPoint? {
                guard let p = pose.point(joint, minConfidence: minConfidence) else { return nil }
                // Coordonnées image : origine en bas à gauche → écran : origine en haut à gauche.
                return CGPoint(x: p.x * scale + dx, y: (ih - p.y) * scale + dy)
            }

            let tracked = Set(trackedSide?.joints ?? [])
            for (a, b) in Self.bones {
                guard let pa = point(a), let pb = point(b) else { continue }
                var path = Path()
                path.move(to: pa)
                path.addLine(to: pb)
                let highlight = tracked.contains(a) && tracked.contains(b)
                context.stroke(
                    path,
                    with: .color(highlight ? .green : .white.opacity(0.45)),
                    style: StrokeStyle(lineWidth: highlight ? 6 : 3, lineCap: .round)
                )
            }
            for joint in Joint.allCases {
                guard let p = point(joint) else { continue }
                let r: CGFloat = tracked.contains(joint) ? 7 : 4
                context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(.white))
            }
        }
        .allowsHitTesting(false)
    }
}
