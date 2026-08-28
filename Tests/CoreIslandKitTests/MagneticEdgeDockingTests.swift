import CoreIslandKit
import CoreGraphics
import Testing

struct MagneticEdgeDockingTests {
    private let screen = CGRect(x: 0, y: 0, width: 1_440, height: 900)
    private let docking = MagneticEdgeDocking(captureDistance: 150, edgeInset: 8)

    @Test func selectsNearestEdge() {
        #expect(docking.nearestEdge(to: CGPoint(x: 720, y: 890), in: screen) == .top)
        #expect(docking.nearestEdge(to: CGPoint(x: 1_430, y: 450), in: screen) == .right)
        #expect(docking.nearestEdge(to: CGPoint(x: 720, y: 4), in: screen) == .bottom)
        #expect(docking.nearestEdge(to: CGPoint(x: 3, y: 450), in: screen) == .left)
    }

    @Test func magnetismStrengthensNearEdge() {
        let distant = docking.magnetism(at: CGPoint(x: 720, y: 450), in: screen)
        let near = docking.magnetism(at: CGPoint(x: 720, y: 875), in: screen)
        #expect(distant == 0)
        #expect(near > 0.8)
    }

    @Test func dockFrameIsFlushAndClamped() {
        let size = CGSize(width: 58, height: 58)
        let right = docking.dockFrame(
            for: .right,
            pointer: CGPoint(x: 1_439, y: 899),
            in: screen,
            size: size
        )
        #expect(right.maxX == screen.maxX - 8)
        #expect(right.maxY == screen.maxY - 8)
    }
}
