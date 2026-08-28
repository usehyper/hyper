import CoreIslandKit
import SwiftUI

@MainActor
final class MagneticEdgeVisualState: ObservableObject {
    @Published private(set) var source = CGPoint.zero
    @Published private(set) var target = CGPoint.zero
    @Published private(set) var intensity: CGFloat = 0
    @Published private(set) var active = false

    func update(
        source: CGPoint,
        screenFrame: CGRect,
        edge: MagneticScreenEdge,
        intensity: CGFloat
    ) {
        self.source = CGPoint(x: source.x - screenFrame.minX, y: screenFrame.maxY - source.y)
        target = switch edge {
        case .top: CGPoint(x: self.source.x, y: 0)
        case .right: CGPoint(x: screenFrame.width, y: self.source.y)
        case .bottom: CGPoint(x: self.source.x, y: screenFrame.height)
        case .left: CGPoint(x: 0, y: self.source.y)
        }
        self.intensity = min(1, max(0, intensity))
        active = true
    }

    func hide() {
        active = false
        intensity = 0
    }
}

/// A transient, pointer-driven field that makes a display edge feel as if it
/// is absorbing the detached Core surface. It is deliberately absent at rest.
struct MagneticEdgeFieldView: View {
    @ObservedObject var state: MagneticEdgeVisualState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !state.active)) { timeline in
            Canvas { context, _ in
                guard state.active, state.intensity > 0.015 else { return }
                let time = timeline.date.timeIntervalSinceReferenceDate
                drawParticles(in: &context, time: time)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawParticles(in context: inout GraphicsContext, time: TimeInterval) {
        let delta = CGPoint(x: state.target.x - state.source.x, y: state.target.y - state.source.y)
        let length = max(1, hypot(delta.x, delta.y))
        let normal = CGPoint(x: -delta.y / length, y: delta.x / length)
        let speed = reduceMotion ? 0.35 : 0.72 + Double(state.intensity) * 1.9

        for index in 0..<52 {
            let seed = Double(index) * 0.618_033_988_75
            let cycle = (time * speed + seed).truncatingRemainder(dividingBy: 1)
            // Particles begin as a loose ink cloud and accelerate sharply as
            // the edge captures them. No continuous line reveals the path.
            let t = CGFloat(cycle * cycle * cycle)
            let taper = 1 - t
            let curl = sin(CGFloat(seed * 31.7 + time * (1.4 + Double(state.intensity))))
            let lateral = curl * (5 + CGFloat(index % 7) * 2.2) * taper
            let point = CGPoint(
                x: state.source.x + delta.x * t + normal.x * lateral,
                y: state.source.y + delta.y * t + normal.y * lateral
            )
            let radius = max(0.55, (2.9 - t * 2.1) * state.intensity)

            var glowContext = context
            glowContext.addFilter(.blur(radius: 3.2 + state.intensity * 2.4))
            glowContext.fill(
                Path(ellipseIn: CGRect(x: point.x - radius * 2, y: point.y - radius * 2, width: radius * 4, height: radius * 4)),
                with: .color((index.isMultiple(of: 4) ? CorePalette.cyan : CorePalette.violet).opacity(0.13 * state.intensity))
            )
            context.fill(
                Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)),
                with: .color(.black.opacity(0.96 * state.intensity))
            )
        }
    }
}
