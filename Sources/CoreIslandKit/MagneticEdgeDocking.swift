import CoreGraphics
import Foundation

public enum MagneticScreenEdge: String, CaseIterable, Codable, Sendable {
    case top
    case right
    case bottom
    case left
}

public struct MagneticEdgeDocking: Sendable {
    public let captureDistance: CGFloat
    public let edgeInset: CGFloat

    public init(captureDistance: CGFloat = 148, edgeInset: CGFloat = 8) {
        self.captureDistance = captureDistance
        self.edgeInset = edgeInset
    }

    public func nearestEdge(to point: CGPoint, in frame: CGRect) -> MagneticScreenEdge {
        let distances: [(MagneticScreenEdge, CGFloat)] = [
            (.top, abs(frame.maxY - point.y)),
            (.right, abs(frame.maxX - point.x)),
            (.bottom, abs(point.y - frame.minY)),
            (.left, abs(point.x - frame.minX)),
        ]
        return distances.min { $0.1 < $1.1 }?.0 ?? .top
    }

    public func magnetism(at point: CGPoint, in frame: CGRect) -> CGFloat {
        let distance = distanceToNearestEdge(from: point, in: frame)
        let linear = min(1, max(0, 1 - distance / captureDistance))
        return linear * linear * (3 - 2 * linear)
    }

    public func attractedPoint(_ point: CGPoint, in frame: CGRect) -> CGPoint {
        let edge = nearestEdge(to: point, in: frame)
        let strength = magnetism(at: point, in: frame)
        let target: CGPoint = switch edge {
        case .top: CGPoint(x: point.x, y: frame.maxY - edgeInset)
        case .right: CGPoint(x: frame.maxX - edgeInset, y: point.y)
        case .bottom: CGPoint(x: point.x, y: frame.minY + edgeInset)
        case .left: CGPoint(x: frame.minX + edgeInset, y: point.y)
        }
        return CGPoint(
            x: point.x + (target.x - point.x) * strength,
            y: point.y + (target.y - point.y) * strength
        )
    }

    public func dockFrame(
        for edge: MagneticScreenEdge,
        pointer: CGPoint,
        in frame: CGRect,
        size: CGSize
    ) -> CGRect {
        let x = min(max(pointer.x - size.width / 2, frame.minX + edgeInset), frame.maxX - edgeInset - size.width)
        let y = min(max(pointer.y - size.height / 2, frame.minY + edgeInset), frame.maxY - edgeInset - size.height)

        return switch edge {
        case .top:
            CGRect(x: x, y: frame.maxY - edgeInset - size.height, width: size.width, height: size.height)
        case .right:
            CGRect(x: frame.maxX - edgeInset - size.width, y: y, width: size.width, height: size.height)
        case .bottom:
            CGRect(x: x, y: frame.minY + edgeInset, width: size.width, height: size.height)
        case .left:
            CGRect(x: frame.minX + edgeInset, y: y, width: size.width, height: size.height)
        }
    }

    private func distanceToNearestEdge(from point: CGPoint, in frame: CGRect) -> CGFloat {
        min(
            abs(frame.maxY - point.y),
            abs(frame.maxX - point.x),
            abs(point.y - frame.minY),
            abs(point.x - frame.minX)
        )
    }
}
