import CoreIslandKit
import SwiftUI

struct SpectralField: View {
    let state: IslandState
    let reduceMotion: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 1 : 1 / 60)) { timeline in
            Canvas(opaque: false, colorMode: .extendedLinear) { graphics, size in
                let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
                drawBase(in: &graphics, size: size)
                drawAurora(in: graphics, size: size, time: time)
                drawEnergy(in: &graphics, size: size, time: time)
                drawHighlight(in: &graphics, size: size, time: time)
            }
        }
        .drawingGroup(opaque: false, colorMode: .extendedLinear)
        .accessibilityHidden(true)
    }

    private func drawBase(in graphics: inout GraphicsContext, size: CGSize) {
        let rect = CGRect(origin: .zero, size: size)
        graphics.fill(
            Path(roundedRect: rect, cornerRadius: min(size.height / 2, 31)),
            with: .linearGradient(
                Gradient(colors: [Color(red: 0.026, green: 0.029, blue: 0.047), .black]),
                startPoint: .zero,
                endPoint: CGPoint(x: size.width, y: size.height)
            )
        )
    }

    private func drawAurora(in graphics: GraphicsContext, size: CGSize, time: Double) {
        var aura = graphics
        aura.blendMode = .plusLighter
        aura.addFilter(.blur(radius: state == .awaitingApproval ? 20 : 13))

        let colors = stateColors
        for index in 0..<7 {
            let anchor = Double(index + 1) / 8
            let phase = time * stateSpeed + Double(index) * 0.93
            let center = CGPoint(
                x: Double(size.width) * anchor + sin(phase * (index.isMultiple(of: 2) ? 0.8 : 1.1)) * Double(size.width) * 0.11,
                y: Double(size.height) * 0.5 + cos(phase * 1.27) * Double(size.height) * 0.22
            )
            let pulse = 0.91 + 0.13 * sin(time * (0.9 + Double(index) * 0.17) + Double(index))
            let diameter = max(size.height * 1.72, 68) * pulse
            let rect = CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)
            aura.opacity = index.isMultiple(of: 2) ? 0.76 : 0.61
            aura.fill(
                Path(ellipseIn: rect),
                with: .radialGradient(
                    Gradient(colors: [colors[index], colors[index].opacity(0)]),
                    center: center,
                    startRadius: 0,
                    endRadius: diameter / 2
                )
            )
        }
    }

    private func drawEnergy(in graphics: inout GraphicsContext, size: CGSize, time: Double) {
        graphics.blendMode = .plusLighter
        switch state {
        case .listening, .speaking: drawListeningWave(in: &graphics, size: size, time: time)
        case .thinking: drawThinkingOrbit(in: &graphics, size: size, time: time)
        case .proposing: drawProposalArc(in: graphics, size: size, time: time)
        case .awaitingApproval: drawApprovalPerimeter(in: &graphics, size: size, time: time)
        case .executing: drawExecutionSweep(in: graphics, size: size, time: time)
        case .complete: drawCompletionBloom(in: graphics, size: size, time: time)
        case .failure: drawFailureSignal(in: &graphics, size: size, time: time)
        case .idle: break
        }
    }

    private func drawListeningWave(in graphics: inout GraphicsContext, size: CGSize, time: Double) {
        var wave = Path()
        for x in stride(from: 13.0, through: size.width - 13, by: 2.0) {
            let normalized = x / size.width
            let envelope = pow(sin(normalized * .pi), 1.8)
            let signal = sin(x * 0.11 - time * 5.2) * 3.8 + sin(x * 0.037 + time * 2.4) * 6.2
            let point = CGPoint(x: x, y: size.height / 2 + signal * envelope)
            if x == 13 { wave.move(to: point) } else { wave.addLine(to: point) }
        }
        var glow = graphics
        glow.addFilter(.blur(radius: 3.5))
        glow.stroke(wave, with: .linearGradient(Gradient(colors: CorePalette.spectrum), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)), lineWidth: 8)
        graphics.stroke(wave, with: .color(.white.opacity(0.63)), lineWidth: 1)
    }

    private func drawThinkingOrbit(in graphics: inout GraphicsContext, size: CGSize, time: Double) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        for ring in 0..<3 {
            let clockwise = ring.isMultiple(of: 2) ? 1.0 : -1.0
            let phase = time * clockwise * (1.45 + Double(ring) * 0.22) + Double(ring) * 1.8
            let radius = min(size.width, size.height) * (0.21 + Double(ring) * 0.085)
            var arc = Path()
            arc.addArc(center: center, radius: radius, startAngle: .radians(phase), endAngle: .radians(phase + 1.5 + Double(ring) * 0.33), clockwise: false)
            graphics.stroke(arc, with: .color(stateColors[ring].opacity(0.88)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        }
    }

    private func drawProposalArc(in graphics: GraphicsContext, size: CGSize, time: Double) {
        var glow = graphics
        glow.addFilter(.blur(radius: 5))
        let travel = 0.32 + 0.62 * ((sin(time * 1.25) + 1) / 2)
        let rect = CGRect(x: 18, y: size.height - 15, width: (size.width - 36) * travel, height: 5)
        glow.fill(Path(roundedRect: rect, cornerRadius: 3), with: .linearGradient(Gradient(colors: [CorePalette.blue, CorePalette.pink, CorePalette.gold]), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
    }

    private func drawApprovalPerimeter(in graphics: inout GraphicsContext, size: CGSize, time: Double) {
        let rect = CGRect(origin: .zero, size: size).insetBy(dx: 1.5, dy: 1.5)
        let path = Path(roundedRect: rect, cornerRadius: 30)
        let movingCenter = CGPoint(
            x: size.width * (0.5 + 0.47 * cos(time * 0.5)),
            y: size.height * (0.5 + 0.47 * sin(time * 0.5))
        )
        var glow = graphics
        glow.addFilter(.blur(radius: 4.5))
        glow.stroke(path, with: .radialGradient(Gradient(colors: [CorePalette.cream, CorePalette.coral, CorePalette.pink.opacity(0)]), center: movingCenter, startRadius: 0, endRadius: size.width * 0.58), lineWidth: 6)
        graphics.stroke(path, with: .color(.white.opacity(0.15)), lineWidth: 0.8)
    }

    private func drawExecutionSweep(in graphics: GraphicsContext, size: CGSize, time: Double) {
        var glow = graphics
        glow.addFilter(.blur(radius: 17))
        let x = (time.truncatingRemainder(dividingBy: 2.15) / 2.15) * (size.width + 120) - 60
        let beam = CGRect(x: x - 42, y: -size.height / 2, width: 84, height: size.height * 2)
        glow.fill(Path(beam), with: .linearGradient(Gradient(colors: [.clear, CorePalette.cream.opacity(0.7), .clear]), startPoint: CGPoint(x: beam.minX, y: 0), endPoint: CGPoint(x: beam.maxX, y: 0)))
    }

    private func drawCompletionBloom(in graphics: GraphicsContext, size: CGSize, time: Double) {
        var glow = graphics
        glow.addFilter(.blur(radius: 10))
        let center = CGPoint(x: 37, y: size.height / 2)
        let radius = 20 + 5 * sin(time * 1.7)
        glow.stroke(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)), with: .radialGradient(Gradient(colors: [CorePalette.cream, CorePalette.gold, CorePalette.pink]), center: center, startRadius: 0, endRadius: radius), lineWidth: 6)
    }

    private func drawFailureSignal(in graphics: inout GraphicsContext, size: CGSize, time: Double) {
        let opacity = 0.22 + 0.12 * (sin(time * 3.1) + 1) / 2
        graphics.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color.red.opacity(opacity)))
    }

    private func drawHighlight(in graphics: inout GraphicsContext, size: CGSize, time: Double) {
        graphics.blendMode = .screen
        let rect = CGRect(x: size.width * 0.14, y: 1, width: size.width * 0.72, height: max(1, size.height * 0.065))
        graphics.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.10 + 0.025 * sin(time))))
    }

    private var stateSpeed: Double {
        switch state {
        case .idle: 0.2
        case .listening, .speaking: 1.35
        case .thinking: 2.0
        case .proposing: 0.7
        case .awaitingApproval: 0.32
        case .executing: 1.7
        case .complete: 0.4
        case .failure: 0.85
        }
    }

    private var stateColors: [Color] {
        switch state {
        case .listening, .speaking: [CorePalette.blue, CorePalette.cyan, CorePalette.violet, CorePalette.pink, CorePalette.cyan, CorePalette.blue, CorePalette.cream]
        case .thinking: [CorePalette.violet, CorePalette.blue, CorePalette.pink, CorePalette.coral, CorePalette.violet, CorePalette.cyan, CorePalette.gold]
        case .proposing: [CorePalette.blue, CorePalette.pink, CorePalette.coral, CorePalette.gold, CorePalette.cream, CorePalette.violet, CorePalette.cyan]
        case .awaitingApproval: [CorePalette.blue, CorePalette.violet, CorePalette.pink, CorePalette.coral, CorePalette.gold, CorePalette.cream, CorePalette.cyan]
        case .executing: [CorePalette.cyan, CorePalette.blue, CorePalette.violet, CorePalette.coral, CorePalette.gold, CorePalette.pink, CorePalette.cream]
        case .complete: [CorePalette.gold, CorePalette.cream, CorePalette.coral, CorePalette.pink, CorePalette.violet, CorePalette.blue, CorePalette.cyan]
        case .failure: [Color.red, CorePalette.coral, CorePalette.pink, Color.red, CorePalette.violet, CorePalette.coral, Color.red]
        case .idle: [CorePalette.blue, CorePalette.violet, CorePalette.pink, CorePalette.coral, CorePalette.gold, CorePalette.cream, CorePalette.cyan]
        }
    }
}
