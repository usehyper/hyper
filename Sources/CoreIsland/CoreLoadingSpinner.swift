import AppKit
import QuartzCore
import SwiftUI

/// Core's compact thinking signal. It deliberately avoids the conventional
/// segmented-spinner metaphor: a quiet energy field, one decaying ripple, and
/// spectral particles flow through a small figure-eight path.
struct CoreLoadingSpinner: NSViewRepresentable {
    let reduceMotion: Bool

    func makeNSView(context: Context) -> CoreThinkingSignalView {
        CoreThinkingSignalView(reduceMotion: reduceMotion)
    }

    func updateNSView(_ view: CoreThinkingSignalView, context: Context) {
        view.update(reduceMotion: reduceMotion)
    }
}

final class CoreThinkingSignalView: NSView {
    private let signalLayer = CALayer()
    private let energyField = CAGradientLayer()
    private let rippleLayer = CAShapeLayer()
    private let coreLayer = CALayer()
    private var particles: [CALayer] = []
    private var reduceMotion: Bool
    private var renderedSize = CGSize.zero

    override var isFlipped: Bool { true }

    init(reduceMotion: Bool) {
        self.reduceMotion = reduceMotion
        super.init(frame: .zero)
        wantsLayer = true
        layer = CALayer()
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.addSublayer(signalLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        guard bounds.size != renderedSize else { return }
        renderedSize = bounds.size
        rebuild()
    }

    func update(reduceMotion: Bool) {
        guard self.reduceMotion != reduceMotion else { return }
        self.reduceMotion = reduceMotion
        rebuild()
    }

    private func rebuild() {
        guard bounds.width > 0, bounds.height > 0 else { return }

        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let diameter = min(bounds.width, bounds.height)
        let colors: [CGColor] = [
            CGColor(red: 0.22, green: 0.72, blue: 1.00, alpha: 1),
            CGColor(red: 0.43, green: 0.48, blue: 1.00, alpha: 1),
            CGColor(red: 0.86, green: 0.34, blue: 0.94, alpha: 1),
            CGColor(red: 1.00, green: 0.39, blue: 0.57, alpha: 1),
            CGColor(red: 1.00, green: 0.75, blue: 0.22, alpha: 1),
            CGColor(red: 0.48, green: 0.95, blue: 0.92, alpha: 1),
        ]

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        signalLayer.frame = bounds
        signalLayer.removeAllAnimations()

        energyField.removeFromSuperlayer()
        energyField.removeAllAnimations()
        energyField.type = .radial
        energyField.frame = bounds.insetBy(dx: 2, dy: 1)
        energyField.startPoint = CGPoint(x: 0.5, y: 0.5)
        energyField.endPoint = CGPoint(x: 1, y: 1)
        energyField.colors = [
            CGColor(red: 0.52, green: 0.68, blue: 1.00, alpha: 0.34),
            CGColor(red: 0.69, green: 0.33, blue: 0.94, alpha: 0.13),
            CGColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.0),
        ]
        energyField.locations = [0, 0.42, 1]
        energyField.opacity = reduceMotion ? 0.34 : 0.64
        energyField.compositingFilter = "screenBlendMode"
        signalLayer.addSublayer(energyField)

        rippleLayer.removeFromSuperlayer()
        rippleLayer.removeAllAnimations()
        rippleLayer.frame = bounds
        rippleLayer.path = CGPath(
            ellipseIn: CGRect(
                x: center.x - diameter * 0.22,
                y: center.y - diameter * 0.22,
                width: diameter * 0.44,
                height: diameter * 0.44
            ),
            transform: nil
        )
        rippleLayer.fillColor = NSColor.clear.cgColor
        rippleLayer.strokeColor = CGColor(red: 0.56, green: 0.82, blue: 1, alpha: 1)
        rippleLayer.lineWidth = max(0.6, diameter * 0.045)
        rippleLayer.opacity = reduceMotion ? 0.20 : 0
        rippleLayer.compositingFilter = "screenBlendMode"
        signalLayer.addSublayer(rippleLayer)

        coreLayer.removeFromSuperlayer()
        coreLayer.removeAllAnimations()
        let coreDiameter = max(1.6, diameter * 0.105)
        coreLayer.bounds = CGRect(x: 0, y: 0, width: coreDiameter, height: coreDiameter)
        coreLayer.position = center
        coreLayer.cornerRadius = coreDiameter / 2
        coreLayer.backgroundColor = NSColor.white.withAlphaComponent(0.92).cgColor
        coreLayer.shadowColor = colors[0]
        coreLayer.shadowOffset = .zero
        coreLayer.shadowRadius = 3.2
        coreLayer.shadowOpacity = reduceMotion ? 0.26 : 0.72
        signalLayer.addSublayer(coreLayer)

        particles.forEach { $0.removeFromSuperlayer() }
        particles.removeAll(keepingCapacity: true)

        let particleCount = 12
        for index in 0..<particleCount {
            let size = max(1.1, diameter * (index.isMultiple(of: 4) ? 0.105 : 0.070))
            let particle = CALayer()
            particle.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            particle.position = staticParticlePosition(
                index: index,
                count: particleCount,
                center: center,
                diameter: diameter
            )
            particle.cornerRadius = size / 2
            particle.backgroundColor = colors[index % colors.count]
            particle.opacity = reduceMotion ? (index < 4 ? 0.46 : 0.12) : 0.76
            particle.shadowColor = colors[index % colors.count]
            particle.shadowOffset = .zero
            particle.shadowRadius = index.isMultiple(of: 4) ? 3.4 : 2.0
            particle.shadowOpacity = reduceMotion ? 0.18 : 0.72
            particle.compositingFilter = "screenBlendMode"
            signalLayer.addSublayer(particle)
            particles.append(particle)
        }
        CATransaction.commit()

        guard !reduceMotion else { return }
        animateParticles(center: center, diameter: diameter)
        animateEnergyField()
        animateRipple()
        animateCore()
    }

    private func staticParticlePosition(
        index: Int,
        count: Int,
        center: CGPoint,
        diameter: CGFloat
    ) -> CGPoint {
        let phase = CGFloat(index) / CGFloat(count) * .pi * 2
        return CGPoint(
            x: center.x + cos(phase) * diameter * 0.34,
            y: center.y + sin(phase * 2) * diameter * 0.20
        )
    }

    private func animateParticles(center: CGPoint, diameter: CGFloat) {
        let now = signalLayer.convertTime(CACurrentMediaTime(), from: nil)
        let sampleCount = 48

        for (index, particle) in particles.enumerated() {
            let phase = Double(index) / Double(particles.count) * Double.pi * 2
            let direction = index.isMultiple(of: 3) ? -1.0 : 1.0
            let orbitScale = 0.78 + Double(index % 4) * 0.07
            var positions: [NSValue] = []
            positions.reserveCapacity(sampleCount + 1)

            for sample in 0...sampleCount {
                let progress = Double(sample) / Double(sampleCount)
                let angle = phase + direction * progress * Double.pi * 2
                let x = center.x + CGFloat(cos(angle) * Double(diameter) * 0.38 * orbitScale)
                let y = center.y + CGFloat(sin(angle * 2 + phase * 0.32) * Double(diameter) * 0.21)
                positions.append(NSValue(point: NSPoint(x: x, y: y)))
            }

            let duration = 1.55 + Double(index % 5) * 0.11
            let flow = CAKeyframeAnimation(keyPath: "position")
            flow.values = positions
            flow.duration = duration
            flow.repeatCount = .infinity
            flow.calculationMode = .linear
            flow.timingFunction = CAMediaTimingFunction(name: .linear)
            flow.beginTime = now - duration * Double(index) / Double(particles.count)
            particle.add(flow, forKey: "core-thinking-flow")

            let sparkle = CAKeyframeAnimation(keyPath: "opacity")
            sparkle.values = [0.10, 0.94, 0.34, 0.70, 0.10]
            sparkle.keyTimes = [0, 0.16, 0.42, 0.68, 1]
            sparkle.duration = 0.84 + Double(index % 4) * 0.12
            sparkle.repeatCount = .infinity
            sparkle.beginTime = now - Double(index) * 0.09
            sparkle.timingFunctions = Array(
                repeating: CAMediaTimingFunction(name: .easeInEaseOut),
                count: 4
            )
            particle.add(sparkle, forKey: "core-thinking-sparkle")

            let shimmer = CAKeyframeAnimation(keyPath: "transform.scale")
            shimmer.values = [0.56, 1.34, 0.72, 1.02, 0.56]
            shimmer.keyTimes = sparkle.keyTimes
            shimmer.duration = sparkle.duration
            shimmer.repeatCount = .infinity
            shimmer.beginTime = sparkle.beginTime
            shimmer.timingFunctions = sparkle.timingFunctions
            particle.add(shimmer, forKey: "core-thinking-shimmer")
        }
    }

    private func animateEnergyField() {
        let breathe = CAKeyframeAnimation(keyPath: "transform.scale")
        breathe.values = [0.82, 1.10, 0.92, 1.05, 0.82]
        breathe.keyTimes = [0, 0.24, 0.52, 0.76, 1]
        breathe.duration = 2.25
        breathe.repeatCount = .infinity
        breathe.timingFunctions = Array(
            repeating: CAMediaTimingFunction(name: .easeInEaseOut),
            count: 4
        )
        energyField.add(breathe, forKey: "core-thinking-field-breathe")

        let drift = CABasicAnimation(keyPath: "transform.rotation.z")
        drift.fromValue = -0.18
        drift.toValue = CGFloat.pi * 2 - 0.18
        drift.duration = 5.8
        drift.repeatCount = .infinity
        drift.timingFunction = CAMediaTimingFunction(name: .linear)
        energyField.add(drift, forKey: "core-thinking-field-drift")
    }

    private func animateRipple() {
        let scale = CAKeyframeAnimation(keyPath: "transform.scale")
        scale.values = [0.46, 1.0, 1.38]
        scale.keyTimes = [0, 0.64, 1]

        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 0.48, 0]
        fade.keyTimes = [0, 0.24, 1]

        let ripple = CAAnimationGroup()
        ripple.animations = [scale, fade]
        ripple.duration = 1.7
        ripple.repeatCount = .infinity
        ripple.timingFunction = CAMediaTimingFunction(name: .easeOut)
        rippleLayer.add(ripple, forKey: "core-thinking-ripple")
    }

    private func animateCore() {
        let pulse = CAKeyframeAnimation(keyPath: "transform.scale")
        pulse.values = [0.78, 1.18, 0.92, 1.08, 0.78]
        pulse.keyTimes = [0, 0.22, 0.48, 0.74, 1]
        pulse.duration = 1.55
        pulse.repeatCount = .infinity
        pulse.timingFunctions = Array(
            repeating: CAMediaTimingFunction(name: .easeInEaseOut),
            count: 4
        )
        coreLayer.add(pulse, forKey: "core-thinking-core-pulse")
    }
}
