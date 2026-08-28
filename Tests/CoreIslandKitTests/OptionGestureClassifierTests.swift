import Testing
@testable import CoreIslandKit

struct OptionGestureClassifierTests {
    @Test func barePressAndReleaseProducesOneTap() {
        var gesture = OptionGestureClassifier()

        #expect(gesture.optionPressed() == .none)
        #expect(gesture.optionReleased() == .tapped)
        #expect(gesture.optionReleased() == .none)
    }

    @Test func holdBeginsOnceAndReleaseOnlyEndsHold() {
        var gesture = OptionGestureClassifier()

        #expect(gesture.optionPressed() == .none)
        #expect(gesture.holdDelayElapsed() == .holdBegan)
        #expect(gesture.holdDelayElapsed() == .none)
        #expect(gesture.optionReleased() == .holdEnded)
    }

    @Test func optionChordNeverBecomesTapOrHold() {
        var gesture = OptionGestureClassifier()

        #expect(gesture.optionPressed() == .none)
        #expect(gesture.modifierUsed() == .none)
        #expect(gesture.holdDelayElapsed() == .none)
        #expect(gesture.optionReleased() == .none)
    }

    @Test func resetEndsAnActiveHoldWithoutCreatingATap() {
        var gesture = OptionGestureClassifier()

        _ = gesture.optionPressed()
        _ = gesture.holdDelayElapsed()
        #expect(gesture.reset() == .holdEnded)
        #expect(gesture.optionReleased() == .none)
    }

    @Test func inputOutsideAnOptionPressHasNoEffect() {
        var gesture = OptionGestureClassifier()

        #expect(gesture.modifierUsed() == .none)
        #expect(gesture.holdDelayElapsed() == .none)
        #expect(gesture.optionReleased() == .none)
    }
}
