public struct OptionGestureClassifier: Sendable {
    public enum Action: Equatable, Sendable {
        case none
        case tapped
        case holdBegan
        case holdEnded
    }

    public private(set) var isPressed = false
    public private(set) var isHolding = false
    private var wasUsedAsModifier = false

    public init() {}

    public mutating func optionPressed() -> Action {
        guard !isPressed else { return .none }
        isPressed = true
        isHolding = false
        wasUsedAsModifier = false
        return .none
    }

    public mutating func modifierUsed() -> Action {
        guard isPressed else { return .none }
        wasUsedAsModifier = true
        return .none
    }

    public mutating func holdDelayElapsed() -> Action {
        guard isPressed, !isHolding, !wasUsedAsModifier else { return .none }
        isHolding = true
        return .holdBegan
    }

    public mutating func optionReleased() -> Action {
        guard isPressed else { return .none }
        isPressed = false
        defer {
            isHolding = false
            wasUsedAsModifier = false
        }
        if isHolding { return .holdEnded }
        if !wasUsedAsModifier { return .tapped }
        return .none
    }

    public mutating func reset() -> Action {
        let action: Action = isHolding ? .holdEnded : .none
        isPressed = false
        isHolding = false
        wasUsedAsModifier = false
        return action
    }
}
