import AppKit
import SwiftUI

enum IslandPlacement: Equatable {
    case builtInNotch(notchWidth: CGFloat, notchHeight: CGFloat)
    case simulatedNotch(notchWidth: CGFloat, notchHeight: CGFloat)

    static func resolve(for screen: NSScreen) -> IslandPlacement {
        // Deterministic visual validation on machines currently running in
        // clamshell mode. Production launches do not set this override.
        switch ProcessInfo.processInfo.environment["CORE_ISLAND_PREVIEW_PLACEMENT"] {
        case "notch":
            return .builtInNotch(notchWidth: 210, notchHeight: 32)
        case "external":
            return .simulatedNotch(notchWidth: 210, notchHeight: 32)
        default:
            break
        }

        guard screen.isBuiltInDisplay else {
            return .simulatedNotch(notchWidth: 210, notchHeight: 32)
        }

        if
            let left = screen.auxiliaryTopLeftArea,
            let right = screen.auxiliaryTopRightArea,
            right.minX > left.maxX,
            screen.safeAreaInsets.top > 0
        {
            return .builtInNotch(
                notchWidth: right.minX - left.maxX,
                notchHeight: screen.safeAreaInsets.top
            )
        }

        // A built-in panel is not necessarily a notched panel. Without both
        // authoritative auxiliary regions there is no physical housing to
        // extend, so use the same simulated origin as an external display.
        return .simulatedNotch(
            notchWidth: 210,
            notchHeight: 32
        )
    }

    var notchHeight: CGFloat {
        switch self {
        case .builtInNotch(_, let height), .simulatedNotch(_, let height): height
        }
    }

    var notchWidth: CGFloat {
        switch self {
        case .builtInNotch(let width, _), .simulatedNotch(let width, _): width
        }
    }

    /// Keeps expanded content clear of the physical camera housing and gives
    /// the software body enough room to read as an extension of the notch.
    var contentClearance: CGFloat { 8 }

    var isHardwareNotch: Bool {
        if case .builtInNotch = self { return true }
        return false
    }
}

/// Removes the real camera housing from the software-rendered material while
/// retaining one continuous body below it. On a MacBook display the physical
/// black housing supplies the missing center pixels; Core draws only the two
/// side extensions and any content that grows beneath the housing.
struct HardwareNotchSurfaceShape: InsettableShape {
    var phase: CGFloat
    var deformation: CGFloat
    var notchBottomRadius: CGFloat
    var hardwareWidth: CGFloat
    var hardwareHeight: CGFloat
    var insetAmount: CGFloat = 0

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(phase, deformation), notchBottomRadius) }
        set {
            phase = newValue.first.first
            deformation = newValue.first.second
            notchBottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = LiquidIslandShape(
            phase: phase,
            deformation: deformation,
            notchBottomRadius: notchBottomRadius,
            insetAmount: insetAmount
        ).path(in: rect)

        let cutoutWidth = min(max(0, hardwareWidth), rect.width)
        let cutoutHeight = min(max(0, hardwareHeight), rect.height)
        guard cutoutWidth > 0, cutoutHeight > 0 else { return path }

        // Reverse winding makes this center rectangle a true transparent hole
        // when the shape is clipped with an even-odd fill style.
        let cutout = CGRect(
            x: rect.midX - cutoutWidth / 2,
            y: rect.minY,
            width: cutoutWidth,
            height: cutoutHeight
        ).insetBy(dx: -0.5, dy: -0.5)
        var hole = Path()
        hole.move(to: CGPoint(x: cutout.minX, y: cutout.minY))
        hole.addLine(to: CGPoint(x: cutout.minX, y: cutout.maxY))
        hole.addLine(to: CGPoint(x: cutout.maxX, y: cutout.maxY))
        hole.addLine(to: CGPoint(x: cutout.maxX, y: cutout.minY))
        hole.closeSubpath()
        path.addPath(hole)
        return path
    }

    func inset(by amount: CGFloat) -> HardwareNotchSurfaceShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}

/// One liquid notch whose right edge can separate into a compact application
/// wing. At zero progress this is byte-for-byte the original silhouette. As
/// progress approaches one, mass is taken from the right edge, a transparent
/// channel opens, and the detached piece settles into the same notch geometry.
struct DetachedActivityNotchShape: InsettableShape {
    var phase: CGFloat
    var deformation: CGFloat
    var notchBottomRadius: CGFloat
    var splitProgress: CGFloat
    var hardwareWidth: CGFloat = 0
    var hardwareHeight: CGFloat = 0
    var wingWidth: CGFloat = 84
    var wingGap: CGFloat = 12
    var insetAmount: CGFloat = 0

    var animatableData: AnimatablePair<
        AnimatablePair<CGFloat, CGFloat>,
        AnimatablePair<CGFloat, CGFloat>
    > {
        get {
            AnimatablePair(
                AnimatablePair(phase, deformation),
                AnimatablePair(notchBottomRadius, splitProgress)
            )
        }
        set {
            phase = newValue.first.first
            deformation = newValue.first.second
            notchBottomRadius = newValue.second.first
            splitProgress = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let bounds = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard bounds.width > 1, bounds.height > 1 else { return Path() }

        let split = smootherstep(min(max(splitProgress, 0), 1))
        let detachedWidth = min(wingWidth, bounds.width * 0.32) * split
        let channel = min(wingGap, bounds.width * 0.08) * split
        let baseWidth = max(1, bounds.width - detachedWidth - channel)
        let baseRect = CGRect(
            x: bounds.minX,
            y: bounds.minY,
            width: baseWidth,
            height: bounds.height
        )

        var result: Path
        if hardwareWidth > 0, hardwareHeight > 0 {
            result = HardwareNotchSurfaceShape(
                phase: phase,
                deformation: deformation,
                notchBottomRadius: notchBottomRadius,
                hardwareWidth: min(hardwareWidth, baseWidth),
                hardwareHeight: hardwareHeight
            ).path(in: baseRect)
        } else {
            result = LiquidIslandShape(
                phase: phase,
                deformation: deformation,
                notchBottomRadius: notchBottomRadius
            ).path(in: baseRect)
        }

        guard detachedWidth > 1 else { return result }
        let wingRect = CGRect(
            x: baseRect.maxX + channel,
            y: bounds.minY,
            width: detachedWidth,
            height: bounds.height
        )
        result.addPath(
            LiquidIslandShape(
                phase: phase,
                deformation: deformation * 0.55,
                notchBottomRadius: notchBottomRadius
            ).path(in: wingRect)
        )
        return result
    }

    func inset(by amount: CGFloat) -> DetachedActivityNotchShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    private func smootherstep(_ value: CGFloat) -> CGFloat {
        value * value * value * (value * (value * 6 - 15) + 10)
    }
}

struct DynamicNotchShape: InsettableShape {
    var expansionProgress: CGFloat
    var bottomRadius: CGFloat
    var insetAmount: CGFloat = 0

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(expansionProgress, bottomRadius) }
        set {
            expansionProgress = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let bounds = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let progress = min(max(expansionProgress, 0), 1)
        let topRadius = min(6 + 9 * progress, bounds.height * 0.3, bounds.width * 0.25)
        let bottomRadius = min(bottomRadius, bounds.height * 0.48, bounds.width * 0.5)

        // The hardware/fake notch is the origin, not a narrow neck. As the
        // surface expands it becomes one continuous top-attached silhouette;
        // content remains below the camera safe area inside IslandView.
        var path = Path()
        path.move(to: CGPoint(x: bounds.minX, y: bounds.minY))
        path.addLine(to: CGPoint(x: bounds.maxX, y: bounds.minY))
        path.addQuadCurve(
            to: CGPoint(x: bounds.maxX - topRadius, y: bounds.minY + topRadius),
            control: CGPoint(x: bounds.maxX - topRadius, y: bounds.minY)
        )
        path.addLine(to: CGPoint(x: bounds.maxX - topRadius, y: bounds.maxY - bottomRadius))
        path.addQuadCurve(
            to: CGPoint(x: bounds.maxX - topRadius - bottomRadius, y: bounds.maxY),
            control: CGPoint(x: bounds.maxX - topRadius, y: bounds.maxY)
        )
        path.addLine(to: CGPoint(x: bounds.minX + topRadius + bottomRadius, y: bounds.maxY))
        path.addQuadCurve(
            to: CGPoint(x: bounds.minX + topRadius, y: bounds.maxY - bottomRadius),
            control: CGPoint(x: bounds.minX + topRadius, y: bounds.maxY)
        )
        path.addLine(to: CGPoint(x: bounds.minX + topRadius, y: bounds.minY + topRadius))
        path.addQuadCurve(
            to: CGPoint(x: bounds.minX, y: bounds.minY),
            control: CGPoint(x: bounds.minX + topRadius, y: bounds.minY)
        )
        path.closeSubpath()
        return path
    }

    func inset(by amount: CGFloat) -> DynamicNotchShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}

/// Draws only the visible software edge. The open top deliberately has no
/// stroke, so the panel disappears into the display bezel/hardware cutout.
struct DynamicNotchOutline: Shape {
    var expansionProgress: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(expansionProgress, bottomRadius) }
        set {
            expansionProgress = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let progress = min(max(expansionProgress, 0), 1)
        let topRadius = min(6 + 9 * progress, rect.height * 0.3, rect.width * 0.25)
        let bottomRadius = min(bottomRadius, rect.height * 0.48, rect.width * 0.5)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + topRadius, y: rect.minY + topRadius),
            control: CGPoint(x: rect.minX + topRadius, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.minX + topRadius, y: rect.maxY - bottomRadius))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + topRadius + bottomRadius, y: rect.maxY),
            control: CGPoint(x: rect.minX + topRadius, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - topRadius - bottomRadius, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - topRadius, y: rect.maxY - bottomRadius),
            control: CGPoint(x: rect.maxX - topRadius, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - topRadius, y: rect.minY + topRadius))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - topRadius, y: rect.minY)
        )
        return path
    }
}

/// One uninterrupted black-liquid silhouette used from notch → orb → bar.
/// `phase` 0...1 rounds the notch into a sphere; 1...2 relaxes that sphere
/// into the command bar. The topology never changes, so there is no crossfade.
struct LiquidIslandShape: InsettableShape {
    var phase: CGFloat
    var deformation: CGFloat
    var notchBottomRadius: CGFloat
    var insetAmount: CGFloat = 0

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(phase, deformation), notchBottomRadius) }
        set {
            phase = newValue.first.first
            deformation = newValue.first.second
            notchBottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let bounds = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard bounds.width > 1, bounds.height > 1 else { return Path() }

        let notchToOrb = min(max(phase, 0), 1)
        let orbToBar = min(max(phase - 1, 0), 1)

        // The travel state is a true geometric circle—not a rounded square
        // approximated with corner radii. Ignore liquid deformation while the
        // drop is in flight so its silhouette stays perfectly circular.
        if abs(phase - 1) < 0.0001 {
            return Path(ellipseIn: bounds)
        }

        let orbRadius = min(bounds.width, bounds.height) / 2
        // A generous shoulder is what makes the resting surface read as a
        // polished island rather than a black rectangle attached to the bezel.
        let notchTopRadius = min(10, bounds.height * 0.30)
        let notchBottom = min(notchBottomRadius, bounds.height * 0.48)
        let barRadius = min(25, bounds.height * 0.48)
        let topRadius = mix(mix(notchTopRadius, orbRadius, notchToOrb), barRadius, orbToBar)
        let bottomRadius = mix(mix(notchBottom, orbRadius, notchToOrb), barRadius, orbToBar)

        // The notch begins with inward shoulders. They continuously trade
        // places with conventional outer corners as it rounds into the orb.
        let rightTopStart = mix(bounds.maxX, bounds.maxX - topRadius, notchToOrb)
        let rightSideBase = mix(bounds.maxX - topRadius, bounds.maxX, notchToOrb)
        let rightBottomEnd = mix(bounds.maxX - topRadius - bottomRadius, bounds.maxX - bottomRadius, notchToOrb)
        let leftBottomEnd = mix(bounds.minX + topRadius + bottomRadius, bounds.minX + bottomRadius, notchToOrb)
        let leftSideBase = mix(bounds.minX + topRadius, bounds.minX, notchToOrb)
        let leftTopStart = mix(bounds.minX, bounds.minX + topRadius, notchToOrb)

        // Allow the silhouette to visibly store and release energy. Frame
        // deformation supplies the large squash/stretch; this local bulge
        // keeps the edge itself from reading as a rigid rounded rectangle.
        let bulge = deformation * min(12, bounds.width * 0.065)
        let rightSide = min(bounds.maxX, rightSideBase + bulge)
        let leftSide = max(bounds.minX, leftSideBase - bulge)

        var path = Path()
        path.move(to: CGPoint(x: leftTopStart, y: bounds.minY))
        path.addLine(to: CGPoint(x: rightTopStart, y: bounds.minY))
        path.addQuadCurve(
            to: CGPoint(x: rightSide, y: bounds.minY + topRadius),
            control: CGPoint(x: mix(bounds.maxX - topRadius, bounds.maxX, notchToOrb), y: bounds.minY)
        )
        path.addLine(to: CGPoint(x: rightSide, y: bounds.maxY - bottomRadius))
        path.addQuadCurve(
            to: CGPoint(x: rightBottomEnd, y: bounds.maxY),
            control: CGPoint(x: rightSide, y: bounds.maxY)
        )
        path.addLine(to: CGPoint(x: leftBottomEnd, y: bounds.maxY))
        path.addQuadCurve(
            to: CGPoint(x: leftSide, y: bounds.maxY - bottomRadius),
            control: CGPoint(x: leftSide, y: bounds.maxY)
        )
        path.addLine(to: CGPoint(x: leftSide, y: bounds.minY + topRadius))
        path.addQuadCurve(
            to: CGPoint(x: leftTopStart, y: bounds.minY),
            control: CGPoint(x: mix(bounds.minX + topRadius, bounds.minX, notchToOrb), y: bounds.minY)
        )
        path.closeSubpath()
        return path
    }

    func inset(by amount: CGFloat) -> LiquidIslandShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    private func mix(_ start: CGFloat, _ end: CGFloat, _ amount: CGFloat) -> CGFloat {
        start + (end - start) * amount
    }
}

extension NSScreen {
    var isBuiltInDisplay: Bool {
        CGDisplayIsBuiltin(coreDisplayID) != 0
    }
}
