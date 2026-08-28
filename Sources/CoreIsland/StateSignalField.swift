import AppKit
import CoreIslandKit
import CoreImage
import QuartzCore
import SwiftUI

/// Restrained state instrumentation rendered inside the black Core surface.
///
/// The signal is a Core Animation layer tree rather than a SwiftUI TimelineView.
/// Its repeating motion is composited by WindowServer, so Core can remain visibly
/// alive during long tool runs without waking the app 60 times per second.
struct StateSignalField: NSViewRepresentable {
    enum Layout: Equatable {
        case surface
        case isolatedWaveform
        case edgeGlow
    }

    let state: IslandState
    let reduceMotion: Bool
    var layout: Layout = .surface
    var speechSignal: CoreSpeechSignal = .resting

    func makeNSView(context: Context) -> StateSignalView {
        StateSignalView(
            state: state,
            reduceMotion: reduceMotion,
            signalLayout: layout,
            speechSignal: speechSignal
        )
    }

    func updateNSView(_ view: StateSignalView, context: Context) {
        view.update(
            state: state,
            reduceMotion: reduceMotion,
            signalLayout: layout,
            speechSignal: speechSignal
        )
    }
}

final class StateSignalView: NSView {
    private enum Palette {
        static let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
        static let cyan = CGColor(red: 0.04, green: 0.62, blue: 0.98, alpha: 1)
        static let violet = CGColor(red: 0.55, green: 0.42, blue: 1.0, alpha: 1)
        static let coral = CGColor(red: 1, green: 0.54, blue: 0.36, alpha: 1)
        static let gold = CGColor(red: 1, green: 0.78, blue: 0.43, alpha: 1)
    }

    private var signalState: IslandState
    private var reduceMotion: Bool
    private var signalLayout: StateSignalField.Layout
    private var speechSignal: CoreSpeechSignal
    private var renderedSize = CGSize.zero
    private let signalRoot = CALayer()
    private var speechLayers: [CAShapeLayer] = []
    private var speechGlowLayers: [CALayer] = []
    private var speechEdgeLayer: CAGradientLayer?
    private var listeningLayers: [CALayer] = []

    override var isFlipped: Bool { true }

    init(
        state: IslandState,
        reduceMotion: Bool,
        signalLayout: StateSignalField.Layout,
        speechSignal: CoreSpeechSignal
    ) {
        signalState = state
        self.reduceMotion = reduceMotion
        self.signalLayout = signalLayout
        self.speechSignal = speechSignal
        super.init(frame: .zero)
        wantsLayer = true
        layer = CALayer()
        layer?.backgroundColor = signalLayout == .edgeGlow
            ? NSColor.clear.cgColor
            : NSColor.black.cgColor
        layer?.masksToBounds = true
        layer?.addSublayer(signalRoot)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        guard bounds.size != renderedSize else { return }
        renderedSize = bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.frame = bounds
        signalRoot.frame = bounds
        CATransaction.commit()
        rebuild()
    }

    func update(
        state: IslandState,
        reduceMotion: Bool,
        signalLayout: StateSignalField.Layout,
        speechSignal: CoreSpeechSignal
    ) {
        let structureChanged = state != signalState
            || reduceMotion != self.reduceMotion
            || signalLayout != self.signalLayout
        let signalChanged = speechSignal != self.speechSignal
        guard structureChanged || signalChanged else { return }
        signalState = state
        self.reduceMotion = reduceMotion
        self.signalLayout = signalLayout
        self.speechSignal = speechSignal
        layer?.backgroundColor = signalLayout == .edgeGlow
            ? NSColor.clear.cgColor
            : NSColor.black.cgColor
        if structureChanged {
            rebuild()
        } else if state == .speaking {
            applySpeechSignal(animated: !reduceMotion)
        } else if state == .listening {
            applyListeningSignal(animated: !reduceMotion)
        }
    }

    private func rebuild() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        signalRoot.sublayers?.forEach { $0.removeFromSuperlayer() }
        speechLayers.removeAll(keepingCapacity: true)
        speechGlowLayers.removeAll(keepingCapacity: true)
        speechEdgeLayer = nil
        listeningLayers.removeAll(keepingCapacity: true)
        switch signalState {
        case .idle:
            addIdlePulse()
        case .listening:
            addAudioMeter(intensity: 0.72)
        case .speaking:
            if signalLayout == .edgeGlow {
                addSpeakingEdgeGlow()
            } else {
                addSpeakingWaveform()
            }
        case .thinking:
            addThinkingRail()
        case .proposing:
            addPlanSequence()
        case .awaitingApproval:
            addAttentionBoundary()
        case .executing:
            addExecutionThreads()
        case .complete:
            addCompletionPulse()
        case .failure:
            addRepairStitches()
        }
        CATransaction.commit()
    }

    /// A restrained proof-of-life mark. Idle must read as available—not dead,
    /// and never as though Core is still processing work.
    private func addIdlePulse() {
        let heights: [CGFloat] = [2.4, 4.2, 7.2, 4.2, 2.4]
        let centerX = bounds.width - 61
        let centerY = bounds.height / 2
        let now = signalRoot.convertTime(CACurrentMediaTime(), from: nil)

        for (index, height) in heights.enumerated() {
            let bar = CALayer()
            bar.bounds = CGRect(x: 0, y: 0, width: 1.2, height: height)
            bar.position = CGPoint(x: centerX + CGFloat(index - 2) * 2.8, y: centerY)
            bar.cornerRadius = 0.6
            bar.backgroundColor = withAlpha(index == 2 ? Palette.cyan : Palette.white, index == 2 ? 0.55 : 0.22)
            signalRoot.addSublayer(bar)
            guard !reduceMotion else { continue }

            let breath = CAKeyframeAnimation(keyPath: "transform.scale.y")
            breath.values = [0.62, 1, 0.62]
            breath.keyTimes = [0, 0.42, 1]
            breath.duration = 2.4
            breath.beginTime = now - Double(index) * 0.06
            breath.timingFunctions = [
                CAMediaTimingFunction(name: .easeInEaseOut),
                CAMediaTimingFunction(name: .easeInEaseOut),
            ]
            breath.repeatCount = .infinity
            bar.add(breath, forKey: "idle-breath")
        }
    }

    /// Layered, mirrored speech field. These are independent filled ribbons,
    /// not equalizer bars: saturated outer envelopes orbit a hot white core.
    /// Their different phase, harmonic and decay profiles produce the fluid
    /// intersections used by high-end music visualizers while preserving a
    /// calm, readable zero axis inside the compact Core surface.
    private func addSpeakingWaveform() {
        struct WaveLayer {
            let color: CGColor
            let amplitude: CGFloat
            let frequency: CGFloat
            let phase: CGFloat
            let harmonic: CGFloat
            let drift: CGFloat
            let duration: CFTimeInterval
        }

        let isolated = signalLayout == .isolatedWaveform
        let fieldWidth = isolated
            ? max(1, bounds.width)
            : min(144, bounds.width * 0.22)
        let fieldHeight = isolated
            ? max(1, bounds.height * 1.06)
            : min(50, bounds.height * 0.64)
        let originX = isolated ? 0 : bounds.width - fieldWidth - 29
        // The expanded voice surface grows upward from its lower hardware
        // edge. The mirrored lower half is clipped into the island, making the
        // border itself read as the energized zero axis.
        let centerY = isolated ? bounds.maxY - 1.5 : bounds.height / 2
        let frameCount = 30
        let sampleCount = isolated ? 180 : 112
        let now = signalRoot.convertTime(CACurrentMediaTime(), from: nil)

        // The speaking field should feel emitted by the island rather than
        // pasted on top of it. Two nested alpha masks let the color dissolve
        // independently into the black surface above and at both horizontal
        // edges while preserving a luminous lower seam.
        let speechField = CALayer()
        speechField.frame = bounds
        let waveField = CALayer()
        waveField.frame = bounds
        if isolated {
            speechField.mask = horizontalEnvironmentMask()
            waveField.mask = verticalEnvironmentMask()
        }
        speechField.addSublayer(waveField)
        signalRoot.addSublayer(speechField)

        if isolated {
            let edge = CAGradientLayer()
            edge.frame = CGRect(
                x: originX,
                y: centerY - 1.25,
                width: fieldWidth,
                height: 2.5
            )
            edge.colors = [
                CGColor(red: 0.349, green: 0.600, blue: 0.933, alpha: 0.18),
                CGColor(red: 0.588, green: 0.514, blue: 0.890, alpha: 0.76),
                CGColor(red: 0.929, green: 0.365, blue: 0.796, alpha: 0.94),
                CGColor(red: 1.000, green: 0.990, blue: 0.980, alpha: 1.00),
                CGColor(red: 0.949, green: 0.275, blue: 0.478, alpha: 0.94),
                CGColor(red: 0.925, green: 0.659, blue: 0.024, alpha: 0.76),
                CGColor(red: 0.349, green: 0.600, blue: 0.933, alpha: 0.18),
            ]
            edge.locations = [0, 0.17, 0.34, 0.5, 0.66, 0.83, 1]
            edge.startPoint = CGPoint(x: 0, y: 0.5)
            edge.endPoint = CGPoint(x: 1, y: 0.5)
            edge.shadowColor = CGColor(red: 0.929, green: 0.365, blue: 0.796, alpha: 1)
            edge.shadowOpacity = 0.72
            edge.shadowRadius = 5.5
            edge.shadowOffset = CGSize(width: 0, height: -1.5)
            edge.compositingFilter = "screenBlendMode"
            edge.filters = [
                gaussianBlur(radius: 0.7),
                colorControls(saturation: 1.22, contrast: 1.05),
            ]
            waveField.addSublayer(edge)
            speechEdgeLayer = edge
        }

        let layers = [
            // Palette sampled from the supplied Core artwork—not generic Siri colors.
            WaveLayer(color: CGColor(red: 0.349, green: 0.600, blue: 0.933, alpha: 0.62), amplitude: 1.00, frequency: 1.68, phase: 0.84, harmonic: 0.81, drift: -0.88, duration: 1.20), // #5999EE
            WaveLayer(color: CGColor(red: 0.588, green: 0.514, blue: 0.890, alpha: 0.52), amplitude: 0.92, frequency: 1.42, phase: 0.71, harmonic: 1.08, drift: 0.66, duration: 1.34), // #9683E3
            WaveLayer(color: CGColor(red: 0.949, green: 0.275, blue: 0.478, alpha: 0.58), amplitude: 0.88, frequency: 1.82, phase: 0.39, harmonic: 0.88, drift: 0.86, duration: 1.14), // #F2467A
            WaveLayer(color: CGColor(red: 0.925, green: 0.659, blue: 0.024, alpha: 0.50), amplitude: 0.82, frequency: 1.28, phase: 0.05, harmonic: 0.73, drift: 0.72, duration: 1.46), // #ECA806
            WaveLayer(color: CGColor(red: 0.918, green: 0.463, blue: 0.373, alpha: 0.54), amplitude: 0.76, frequency: 1.54, phase: 0.22, harmonic: 1.19, drift: -0.64, duration: 1.28), // #EA765F
            WaveLayer(color: CGColor(red: 0.929, green: 0.365, blue: 0.796, alpha: 0.56), amplitude: 0.72, frequency: 2.08, phase: 0.56, harmonic: 1.36, drift: -0.78, duration: 1.02), // #ED5DCB
            WaveLayer(color: CGColor(red: 1.00, green: 0.99, blue: 0.98, alpha: 0.62), amplitude: 0.28, frequency: 1.46, phase: 0.13, harmonic: 1.12, drift: 0.54, duration: 0.88),
        ]

        for (index, layer) in layers.enumerated() {
            let shape = CAShapeLayer()
            shape.frame = bounds
            shape.fillColor = layer.color
            shape.strokeColor = nil
            shape.allowsEdgeAntialiasing = true
            shape.shadowColor = layer.color
            shape.shadowOpacity = index == layers.count - 1 ? 0.38 : 0.22
            shape.shadowRadius = index == layers.count - 1 ? 4.4 : 3.2
            shape.shadowOffset = .zero
            // Screen blending turns intersections into emitted light: hues
            // remain saturated individually, then naturally climb toward the
            // hot white vocal core where several ribbons overlap.
            shape.compositingFilter = "screenBlendMode"
            shape.filters = [
                gaussianBlur(radius: index == layers.count - 1 ? 0.55 : 1.2),
                colorControls(
                    saturation: index == layers.count - 1 ? 1.0 : 1.34,
                    contrast: index == layers.count - 1 ? 1.03 : 1.08
                ),
            ]
            let restingPath = speechRibbonPath(
                originX: originX,
                centerY: centerY,
                width: fieldWidth,
                height: fieldHeight,
                sampleCount: sampleCount,
                amplitude: reduceMotion ? layer.amplitude * 0.58 : layer.amplitude,
                frequency: layer.frequency,
                phase: layer.phase,
                harmonic: layer.harmonic
            )
            shape.path = restingPath
            waveField.addSublayer(shape)
            speechLayers.append(shape)
            guard !reduceMotion else { continue }

            let motion = CAKeyframeAnimation(keyPath: "path")
            motion.values = (0...frameCount).map { frame in
                let time = CGFloat(frame) / CGFloat(frameCount)
                let breathingAmplitude = layer.amplitude
                    * (0.82 + 0.18 * sin((time + layer.phase) * .pi * 2))
                return speechRibbonPath(
                    originX: originX,
                    centerY: centerY,
                    width: fieldWidth,
                    height: fieldHeight,
                    sampleCount: sampleCount,
                    amplitude: breathingAmplitude,
                    frequency: layer.frequency,
                    phase: layer.phase + time * layer.drift,
                    harmonic: layer.harmonic
                )
            }
            motion.keyTimes = (0...frameCount).map {
                NSNumber(value: Double($0) / Double(frameCount))
            }
            motion.timingFunctions = Array(
                repeating: CAMediaTimingFunction(name: .linear),
                count: frameCount
            )
            motion.duration = layer.duration
            motion.beginTime = now - Double(index) * 0.07
            motion.repeatCount = .infinity
            motion.isRemovedOnCompletion = false
            shape.add(motion, forKey: "layered-speech-wave")
        }
        applySpeechSignal(animated: false)
    }

    private func applySpeechSignal(animated: Bool) {
        guard !speechLayers.isEmpty || !speechGlowLayers.isEmpty else { return }
        let bands: [Double] = [
            speechSignal.low * 0.45 + speechSignal.mid * 0.55,
            speechSignal.mid,
            speechSignal.presence,
            speechSignal.low,
            speechSignal.low * 0.62 + speechSignal.mid * 0.38,
            speechSignal.high,
            speechSignal.level,
        ]

        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? 0.085 : 0)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        for (index, layer) in speechLayers.enumerated() {
            let energy = CGFloat(min(1, max(0, bands[index])))
            let scale = 0.12 + energy * (index == speechLayers.count - 1 ? 0.92 : 1.08)
            layer.setAffineTransform(CGAffineTransform(scaleX: 1, y: scale))
            layer.opacity = Float(0.42 + energy * 0.58)
        }
        for (index, layer) in speechGlowLayers.enumerated() {
            let rawEnergy: Double = switch index {
            case 0: speechSignal.level * 0.52 + speechSignal.presence * 0.48
            case 1: speechSignal.mid * 0.58 + speechSignal.high * 0.42
            default: speechSignal.level
            }
            let energy = CGFloat(min(1, max(0, rawEnergy)))
            let opacity: CGFloat = switch index {
            case 0: 0.08 + energy * 0.28
            case 1: 0.18 + energy * 0.66
            default: 0.42 + energy * 0.58
            }
            layer.opacity = Float(opacity)
            let scaleY = index == 1 ? 0.72 + energy * 0.34 : 1
            layer.setAffineTransform(CGAffineTransform(scaleX: 1, y: scaleY))
        }
        speechEdgeLayer?.opacity = Float(0.26 + speechSignal.level * 0.74)
        CATransaction.commit()
    }

    /// Voice is expressed as light inside the hardware-black material—not as
    /// a chart. A restrained full-surface atmosphere and a brighter opposing
    /// underglow borrow the layering logic of music visualizers, while the hot
    /// lower seam keeps the effect optically attached to the island.
    private func addSpeakingEdgeGlow() {
        let colors = [
            CGColor(red: 0.349, green: 0.600, blue: 0.933, alpha: 0.32),
            CGColor(red: 0.588, green: 0.514, blue: 0.890, alpha: 0.66),
            CGColor(red: 0.929, green: 0.365, blue: 0.796, alpha: 0.82),
            CGColor(red: 1.000, green: 0.990, blue: 0.980, alpha: 0.96),
            CGColor(red: 0.949, green: 0.275, blue: 0.478, alpha: 0.84),
            CGColor(red: 0.925, green: 0.659, blue: 0.024, alpha: 0.62),
            CGColor(red: 0.349, green: 0.600, blue: 0.933, alpha: 0.30),
        ]
        let locations: [NSNumber] = [0, 0.15, 0.32, 0.5, 0.67, 0.84, 1]

        let atmosphere = CAGradientLayer()
        atmosphere.frame = bounds.insetBy(dx: 2, dy: 1)
        atmosphere.colors = colors
        atmosphere.locations = locations
        atmosphere.startPoint = CGPoint(x: 0, y: 0.5)
        atmosphere.endPoint = CGPoint(x: 1, y: 0.5)
        atmosphere.compositingFilter = "screenBlendMode"
        atmosphere.filters = [
            gaussianBlur(radius: 8.5),
            colorControls(saturation: 1.38, contrast: 1.08),
        ]
        atmosphere.mask = fullSurfaceGlowMask(frame: atmosphere.bounds)
        signalRoot.addSublayer(atmosphere)
        speechGlowLayers.append(atmosphere)
        addEdgeColorFlow(to: atmosphere, phase: 0, reverse: false)

        let underglowHeight = min(38, max(20, bounds.height * 0.44))
        let underglow = CAGradientLayer()
        underglow.frame = CGRect(
            x: 7,
            y: bounds.maxY - underglowHeight,
            width: max(1, bounds.width - 14),
            height: underglowHeight
        )
        underglow.colors = Array(colors.dropFirst(2)) + Array(colors.prefix(2))
        underglow.locations = locations
        underglow.startPoint = CGPoint(x: 0, y: 0.5)
        underglow.endPoint = CGPoint(x: 1, y: 0.5)
        underglow.compositingFilter = "screenBlendMode"
        underglow.filters = [
            gaussianBlur(radius: 5.2),
            colorControls(saturation: 1.42, contrast: 1.10),
        ]
        underglow.mask = verticalGlowMask(frame: underglow.bounds)
        signalRoot.addSublayer(underglow)
        speechGlowLayers.append(underglow)
        addEdgeColorFlow(to: underglow, phase: 0.31, reverse: true)

        let seam = CAGradientLayer()
        seam.frame = CGRect(x: 14, y: bounds.maxY - 1.4, width: max(1, bounds.width - 28), height: 1.4)
        seam.colors = colors.map { $0.copy(alpha: min(1, $0.alpha + 0.18)) ?? $0 }
        seam.locations = locations
        seam.startPoint = CGPoint(x: 0, y: 0.5)
        seam.endPoint = CGPoint(x: 1, y: 0.5)
        seam.compositingFilter = "screenBlendMode"
        seam.filters = [gaussianBlur(radius: 0.65)]
        signalRoot.addSublayer(seam)
        speechGlowLayers.append(seam)
        addEdgeColorFlow(to: seam, phase: 0.18, reverse: false)

        applySpeechSignal(animated: false)
    }

    private func addEdgeColorFlow(
        to layer: CAGradientLayer,
        phase: CFTimeInterval,
        reverse: Bool
    ) {
        guard !reduceMotion else { return }
        let flow = CAKeyframeAnimation(keyPath: "locations")
        flow.values = [
            [0, 0.11, 0.27, 0.46, 0.64, 0.83, 1],
            [0, 0.19, 0.38, 0.55, 0.73, 0.90, 1],
            [0, 0.15, 0.32, 0.50, 0.67, 0.84, 1],
        ]
        flow.keyTimes = [0, 0.52, 1]
        flow.timingFunctions = [
            CAMediaTimingFunction(name: .easeInEaseOut),
            CAMediaTimingFunction(name: .easeInEaseOut),
        ]
        flow.duration = 1.15
        flow.beginTime = signalRoot.convertTime(CACurrentMediaTime(), from: nil) - phase
        flow.repeatCount = .infinity
        flow.isRemovedOnCompletion = false
        layer.add(flow, forKey: "speaking-color-flow")

        let travel = CAKeyframeAnimation(keyPath: "transform.translation.x")
        travel.values = reverse ? [5, -5, 5] : [-5, 5, -5]
        travel.keyTimes = [0, 0.5, 1]
        travel.timingFunctions = [
            CAMediaTimingFunction(name: .easeInEaseOut),
            CAMediaTimingFunction(name: .easeInEaseOut),
        ]
        travel.duration = 1.42
        travel.beginTime = flow.beginTime
        travel.repeatCount = .infinity
        travel.isRemovedOnCompletion = false
        layer.add(travel, forKey: "speaking-light-travel")
    }

    private func fullSurfaceGlowMask(frame: CGRect) -> CAGradientLayer {
        let mask = CAGradientLayer()
        mask.frame = frame
        mask.colors = [
            NSColor.white.withAlphaComponent(0.08).cgColor,
            NSColor.white.withAlphaComponent(0.14).cgColor,
            NSColor.white.withAlphaComponent(0.34).cgColor,
            NSColor.white.withAlphaComponent(0.82).cgColor,
            NSColor.white.cgColor,
        ]
        mask.locations = [0, 0.24, 0.52, 0.80, 1]
        mask.startPoint = CGPoint(x: 0.5, y: 0)
        mask.endPoint = CGPoint(x: 0.5, y: 1)
        return mask
    }

    private func verticalGlowMask(frame: CGRect) -> CAGradientLayer {
        let mask = CAGradientLayer()
        mask.frame = frame
        mask.colors = [
            NSColor.clear.cgColor,
            NSColor.white.withAlphaComponent(0.10).cgColor,
            NSColor.white.withAlphaComponent(0.56).cgColor,
            NSColor.white.cgColor,
        ]
        mask.locations = [0, 0.16, 0.56, 1]
        mask.startPoint = CGPoint(x: 0.5, y: 0)
        mask.endPoint = CGPoint(x: 0.5, y: 1)
        return mask
    }

    private func speechRibbonPath(
        originX: CGFloat,
        centerY: CGFloat,
        width: CGFloat,
        height: CGFloat,
        sampleCount: Int,
        amplitude: CGFloat,
        frequency: CGFloat,
        phase: CGFloat,
        harmonic: CGFloat
    ) -> CGPath {
        let path = CGMutablePath()
        var halfHeights = [CGFloat]()
        halfHeights.reserveCapacity(sampleCount)

        for sample in 0..<sampleCount {
            let u = CGFloat(sample) / CGFloat(sampleCount - 1)
            let taper = pow(max(0, sin(u * .pi)), 0.74)
            let primary = pow(abs(sin((u * frequency + phase) * .pi * 2)), 0.78)
            let secondary = pow(abs(sin((u * frequency * harmonic - phase * 0.63 + 0.19) * .pi * 2)), 1.18)
            let slowBody = 0.5 + 0.5 * sin((u * 0.82 - phase * 0.31 + 0.08) * .pi * 2)
            let energy = 0.18 + primary * 0.48 + secondary * 0.21 + slowBody * 0.13
            halfHeights.append(max(0.18, height * 0.5 * amplitude * taper * energy))
        }

        path.move(to: CGPoint(x: originX, y: centerY))
        for sample in 0..<sampleCount {
            let u = CGFloat(sample) / CGFloat(sampleCount - 1)
            path.addLine(to: CGPoint(
                x: originX + u * width,
                y: centerY - halfHeights[sample]
            ))
        }
        for sample in stride(from: sampleCount - 1, through: 0, by: -1) {
            let u = CGFloat(sample) / CGFloat(sampleCount - 1)
            path.addLine(to: CGPoint(
                x: originX + u * width,
                y: centerY + halfHeights[sample]
            ))
        }
        path.closeSubpath()
        return path
    }

    private func addAudioMeter(intensity: CGFloat) {
        let count = 11
        let spacing: CGFloat = 5.6
        let width: CGFloat = 2.4
        let totalWidth = CGFloat(count - 1) * spacing + width
        let originX = max(bounds.width * 0.66, bounds.width - totalWidth - 24)
        let centerY = bounds.height / 2
        for index in 0..<count {
            let normalized = CGFloat(index) / CGFloat(count - 1)
            let envelope = pow(sin(normalized * .pi), 0.72)
            let maxHeight = max(4.8, (7 + 19 * envelope) * intensity)
            let bar = CALayer()
            bar.bounds = CGRect(x: 0, y: 0, width: width, height: maxHeight)
            bar.position = CGPoint(x: originX + CGFloat(index) * spacing, y: centerY)
            bar.cornerRadius = 1.2
            bar.backgroundColor = withAlpha(index >= count - 3 ? Palette.cyan : Palette.white, 0.32 + envelope * 0.56)
            signalRoot.addSublayer(bar)
            listeningLayers.append(bar)
        }
        applyListeningSignal(animated: false)
    }

    private func applyListeningSignal(animated: Bool) {
        guard !listeningLayers.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setAnimationDuration(animated ? 0.075 : 0)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        for (index, layer) in listeningLayers.enumerated() {
            let position = Double(index) / Double(max(1, listeningLayers.count - 1))
            let centerEnvelope = pow(sin(position * .pi), 0.72)
            let band: Double = switch index % 3 {
            case 0: speechSignal.low
            case 1: speechSignal.mid
            default: speechSignal.high
            }
            let energy = min(1, max(0, band * 0.72 + speechSignal.level * 0.28))
            let scale = 0.10 + CGFloat(energy) * (0.48 + CGFloat(centerEnvelope) * 0.52)
            layer.setAffineTransform(CGAffineTransform(scaleX: 1, y: scale))
            layer.opacity = Float(0.24 + energy * 0.76)
        }
        CATransaction.commit()
    }

    private func addThinkingRail() {
        // Thinking is a compact cognitive field, not a loading spinner. Three
        // counter-rotating inference paths share one bright evidence seed. The
        // unequal ellipses keep the mark alive without reading as generic dots.
        let center = CGPoint(x: bounds.width - 54, y: bounds.height / 2)
        let orbitSpecs: [(rx: CGFloat, ry: CGFloat, rotation: CGFloat, color: CGColor, duration: CFTimeInterval)] = [
            (27.5, 8.5, -0.30, Palette.cyan, 2.35),
            (23, 12, 0.58, Palette.violet, 2.85),
            (18, 15.5, -0.82, Palette.gold, 3.25),
        ]
        let now = signalRoot.convertTime(CACurrentMediaTime(), from: nil)

        for (index, spec) in orbitSpecs.enumerated() {
            let container = CALayer()
            container.frame = bounds

            let path = CGMutablePath()
            path.addEllipse(in: CGRect(
                x: center.x - spec.rx,
                y: center.y - spec.ry,
                width: spec.rx * 2,
                height: spec.ry * 2
            ))

            let rail = CAShapeLayer()
            rail.frame = bounds
            rail.path = path
            rail.fillColor = nil
            rail.strokeColor = withAlpha(spec.color, index == 1 ? 0.16 : 0.11)
            rail.lineWidth = 0.8
            container.addSublayer(rail)

            let signal = CAShapeLayer()
            signal.frame = bounds
            signal.path = path
            signal.fillColor = nil
            signal.strokeColor = withAlpha(spec.color, 0.92)
            signal.lineWidth = index == 0 ? 1.95 : 1.45
            signal.lineCap = .round
            signal.strokeStart = 0.02
            signal.strokeEnd = 0.20
            signal.shadowColor = spec.color
            signal.shadowOpacity = 0.24
            signal.shadowRadius = 2.4
            container.addSublayer(signal)

            container.setAffineTransform(CGAffineTransform(rotationAngle: spec.rotation))
            signalRoot.addSublayer(container)
            guard !reduceMotion else { continue }

            let head = CAKeyframeAnimation(keyPath: "strokeEnd")
            head.values = [0.18, 1.0, 1.0]
            head.keyTimes = [0, 0.78, 1]
            head.duration = spec.duration
            head.repeatCount = .infinity
            head.timingFunctions = [
                CAMediaTimingFunction(name: .easeInEaseOut),
                CAMediaTimingFunction(name: .linear),
            ]
            head.beginTime = now - Double(index) * 0.42

            let tail = CAKeyframeAnimation(keyPath: "strokeStart")
            tail.values = [0.0, 0.0, 0.82]
            tail.keyTimes = [0, 0.22, 1]
            tail.duration = spec.duration
            tail.repeatCount = .infinity
            tail.timingFunctions = [
                CAMediaTimingFunction(name: .linear),
                CAMediaTimingFunction(name: .easeInEaseOut),
            ]
            tail.beginTime = head.beginTime
            signal.add(head, forKey: "inference-head")
            signal.add(tail, forKey: "inference-tail")
        }

        let seed = CALayer()
        seed.bounds = CGRect(x: 0, y: 0, width: 5.2, height: 5.2)
        seed.position = center
        seed.cornerRadius = 2.6
        seed.backgroundColor = withAlpha(Palette.white, 0.92)
        seed.shadowColor = Palette.gold
        seed.shadowOpacity = 0.34
        seed.shadowRadius = 3
        signalRoot.addSublayer(seed)
        guard !reduceMotion else { return }
        let breath = CAKeyframeAnimation(keyPath: "transform.scale")
        breath.values = [0.76, 1.18, 0.76]
        breath.keyTimes = [0, 0.42, 1]
        breath.duration = 1.8
        breath.repeatCount = .infinity
        breath.timingFunctions = [
            CAMediaTimingFunction(name: .easeInEaseOut),
            CAMediaTimingFunction(name: .easeInEaseOut),
        ]
        seed.add(breath, forKey: "evidence-breath")
    }

    private func addPlanSequence() {
        let startX = bounds.width - 104
        let y = bounds.height - 18
        signalRoot.addSublayer(line(from: CGPoint(x: startX, y: y), to: CGPoint(x: bounds.width - 22, y: y), color: withAlpha(Palette.white, 0.12)))
        let now = signalRoot.convertTime(CACurrentMediaTime(), from: nil)
        for index in 0..<3 {
            let dot = CALayer()
            dot.bounds = CGRect(x: 0, y: 0, width: 6, height: 6)
            dot.position = CGPoint(x: startX + CGFloat(index) * 41, y: y)
            dot.cornerRadius = 3
            dot.backgroundColor = index == 0 ? Palette.cyan : withAlpha(Palette.white, 0.34)
            signalRoot.addSublayer(dot)
            guard !reduceMotion else { continue }
            let pulse = CAKeyframeAnimation(keyPath: "transform.scale")
            pulse.values = [0.72, 1.35, 0.72]
            pulse.keyTimes = [0, 0.32, 1]
            pulse.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut)]
            pulse.duration = 1.26
            pulse.beginTime = now + Double(index) * 0.16
            pulse.repeatCount = .infinity
            dot.add(pulse, forKey: "plan")
        }
    }

    private func addAttentionBoundary() {
        let inset: CGFloat = 1.5
        let rect = bounds.insetBy(dx: inset, dy: inset)
        let border = CAShapeLayer()
        border.frame = bounds
        border.path = CGPath(roundedRect: rect, cornerWidth: min(25, bounds.height * 0.28), cornerHeight: min(25, bounds.height * 0.28), transform: nil)
        border.fillColor = nil
        border.strokeColor = withAlpha(Palette.white, 0.11)
        border.lineWidth = 0.7
        signalRoot.addSublayer(border)

        let focus = CAGradientLayer()
        focus.colors = [withAlpha(Palette.gold, 0), withAlpha(Palette.gold, 0.75), withAlpha(Palette.gold, 0)]
        focus.startPoint = CGPoint(x: 0, y: 0.5)
        focus.endPoint = CGPoint(x: 1, y: 0.5)
        focus.bounds = CGRect(x: 0, y: 0, width: 26, height: 2.4)
        focus.position = CGPoint(x: reduceMotion ? rect.midX : rect.minX + 13, y: rect.maxY - 1.2)
        focus.shadowColor = Palette.gold
        focus.shadowOpacity = 0.35
        focus.shadowRadius = 2.5
        signalRoot.addSublayer(focus)
        guard !reduceMotion else { return }
        let sweep = CABasicAnimation(keyPath: "position.x")
        sweep.fromValue = rect.minX + 13
        sweep.toValue = rect.maxX - 13
        sweep.duration = 2.1
        sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        sweep.autoreverses = true
        sweep.repeatCount = .infinity
        focus.add(sweep, forKey: "approval")
    }

    private func addExecutionThreads() {
        let originX = bounds.width - 100
        let width: CGFloat = 66
        let now = signalRoot.convertTime(CACurrentMediaTime(), from: nil)
        for index in 0..<3 {
            let y = bounds.height / 2 + CGFloat(index - 1) * 6
            signalRoot.addSublayer(line(from: CGPoint(x: originX, y: y), to: CGPoint(x: originX + width, y: y), color: withAlpha(Palette.white, 0.08)))
            let signal = CALayer()
            signal.bounds = CGRect(x: 0, y: 0, width: 14, height: 1.8)
            signal.position = CGPoint(x: reduceMotion ? originX + width * 0.5 : originX + 7, y: y)
            signal.cornerRadius = 0.9
            signal.backgroundColor = withAlpha(index == 1 ? Palette.cyan : Palette.white, index == 1 ? 0.88 : 0.45)
            signalRoot.addSublayer(signal)
            guard !reduceMotion else { continue }
            let travel = CABasicAnimation(keyPath: "position.x")
            travel.fromValue = originX + 7
            travel.toValue = originX + width - 7
            travel.duration = 1.08 + Double(index) * 0.08
            travel.beginTime = now - Double(index) * 0.19
            travel.timingFunction = CAMediaTimingFunction(name: .linear)
            travel.repeatCount = .infinity
            signal.add(travel, forKey: "execution")
        }
    }

    private func addCompletionPulse() {
        let center = CGPoint(x: 38, y: bounds.height / 2)
        let ring = CAShapeLayer()
        ring.bounds = CGRect(x: 0, y: 0, width: 28, height: 28)
        ring.position = center
        ring.path = CGPath(ellipseIn: ring.bounds, transform: nil)
        ring.fillColor = nil
        ring.strokeColor = withAlpha(Palette.cyan, reduceMotion ? 0.22 : 0.35)
        ring.lineWidth = 1
        signalRoot.addSublayer(ring)
        guard !reduceMotion else { return }
        let bloom = CAAnimationGroup()
        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 0.55
        scale.toValue = 1.9
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.5
        fade.toValue = 0
        bloom.animations = [scale, fade]
        bloom.duration = 0.56
        bloom.timingFunction = CAMediaTimingFunction(name: .easeOut)
        bloom.fillMode = .forwards
        bloom.isRemovedOnCompletion = false
        ring.add(bloom, forKey: "completion")
    }

    private func addRepairStitches() {
        let startX = bounds.width - 78
        let y = bounds.height / 2
        let now = signalRoot.convertTime(CACurrentMediaTime(), from: nil)
        for index in 0..<4 {
            let stitch = CALayer()
            stitch.bounds = CGRect(x: 0, y: 0, width: 1.8, height: 14)
            stitch.position = CGPoint(x: startX + CGFloat(index) * 14, y: y)
            stitch.cornerRadius = 0.9
            stitch.backgroundColor = withAlpha(index == 0 ? Palette.coral : Palette.white, index == 0 ? 0.86 : 0.22)
            stitch.setAffineTransform(CGAffineTransform(scaleX: 1, y: 0.5))
            signalRoot.addSublayer(stitch)
            guard !reduceMotion else { continue }
            let repair = CAKeyframeAnimation(keyPath: "transform.scale.y")
            repair.values = [0.5, 1, 0.5]
            repair.keyTimes = [0, 0.24, 1]
            repair.duration = 1.12
            repair.beginTime = now + Double(index) * 0.12
            repair.repeatCount = .infinity
            repair.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut)]
            stitch.add(repair, forKey: "repair")
        }
    }

    private func line(from start: CGPoint, to end: CGPoint, color: CGColor) -> CAShapeLayer {
        let path = CGMutablePath()
        path.move(to: start)
        path.addLine(to: end)
        let line = CAShapeLayer()
        line.frame = bounds
        line.path = path
        line.fillColor = nil
        line.strokeColor = color
        line.lineWidth = 1
        return line
    }

    private func withAlpha(_ color: CGColor, _ alpha: CGFloat) -> CGColor {
        color.copy(alpha: alpha) ?? color
    }

    private func gaussianBlur(radius: CGFloat) -> CIFilter {
        let filter = CIFilter(name: "CIGaussianBlur")!
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        return filter
    }

    private func colorControls(saturation: CGFloat, contrast: CGFloat) -> CIFilter {
        let filter = CIFilter(name: "CIColorControls")!
        filter.setValue(saturation, forKey: kCIInputSaturationKey)
        filter.setValue(contrast, forKey: kCIInputContrastKey)
        return filter
    }

    private func horizontalEnvironmentMask() -> CAGradientLayer {
        let mask = CAGradientLayer()
        mask.frame = bounds
        mask.colors = [
            NSColor.clear.cgColor,
            NSColor.white.withAlphaComponent(0.12).cgColor,
            NSColor.white.withAlphaComponent(0.82).cgColor,
            NSColor.white.cgColor,
            NSColor.white.cgColor,
            NSColor.white.withAlphaComponent(0.82).cgColor,
            NSColor.white.withAlphaComponent(0.12).cgColor,
            NSColor.clear.cgColor,
        ]
        mask.locations = [0, 0.025, 0.085, 0.18, 0.82, 0.915, 0.975, 1]
        mask.startPoint = CGPoint(x: 0, y: 0.5)
        mask.endPoint = CGPoint(x: 1, y: 0.5)
        return mask
    }

    private func verticalEnvironmentMask() -> CAGradientLayer {
        let mask = CAGradientLayer()
        mask.frame = bounds
        mask.colors = [
            NSColor.clear.cgColor,
            NSColor.white.withAlphaComponent(0.06).cgColor,
            NSColor.white.withAlphaComponent(0.36).cgColor,
            NSColor.white.withAlphaComponent(0.88).cgColor,
            NSColor.white.cgColor,
        ]
        mask.locations = [0, 0.12, 0.38, 0.74, 1]
        mask.startPoint = CGPoint(x: 0.5, y: 0)
        mask.endPoint = CGPoint(x: 0.5, y: 1)
        return mask
    }
}
