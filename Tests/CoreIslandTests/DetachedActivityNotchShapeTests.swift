@testable import CoreIsland
import CoreGraphics
import SwiftUI
import Testing

@Suite("Detached activity notch geometry")
struct DetachedActivityNotchShapeTests {
    private let rect = CGRect(x: 0, y: 0, width: 416, height: 60)

    @Test("closed state remains one continuous notch")
    func closedStateIsContinuous() {
        let path = shape(progress: 0).path(in: rect)

        #expect(path.contains(CGPoint(x: 100, y: 24), eoFill: true))
        #expect(path.contains(CGPoint(x: 326, y: 24), eoFill: true))
        #expect(path.contains(CGPoint(x: 390, y: 24), eoFill: true))
    }

    @Test("open state creates a real transparent channel and detached wing")
    func openStateSeparatesTheWing() {
        let path = shape(progress: 1).path(in: rect)

        #expect(path.contains(CGPoint(x: 100, y: 24), eoFill: true))
        #expect(!path.contains(CGPoint(x: 326, y: 24), eoFill: true))
        #expect(path.contains(CGPoint(x: 390, y: 24), eoFill: true))
    }

    @Test("mid-morph opens progressively rather than popping")
    func intermediateStateHasPartialSeparation() {
        let path = shape(progress: 0.5).path(in: rect)

        #expect(path.contains(CGPoint(x: 100, y: 24), eoFill: true))
        #expect(!path.contains(CGPoint(x: 371, y: 24), eoFill: true))
        #expect(path.contains(CGPoint(x: 390, y: 24), eoFill: true))
    }

    private func shape(progress: CGFloat) -> DetachedActivityNotchShape {
        DetachedActivityNotchShape(
            phase: 0,
            deformation: 0,
            notchBottomRadius: 24,
            splitProgress: progress
        )
    }
}
