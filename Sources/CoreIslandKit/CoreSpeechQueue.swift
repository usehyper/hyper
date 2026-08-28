public struct CoreSpeechQueue: Sendable {
    public enum Action: Equatable, Sendable {
        case none
        case speak(String)
        case finished
    }

    private var queued: [String] = []
    private var isSpeaking = false
    private var inputFinished = true
    private var completionReported = true

    public init() {}

    public mutating func begin() {
        queued.removeAll()
        isSpeaking = false
        inputFinished = false
        completionReported = false
    }

    public mutating func enqueue(_ text: String) -> Action {
        guard !inputFinished else { return .none }
        queued.append(text)
        return scheduleNext()
    }

    public mutating func finishInput() -> Action {
        inputFinished = true
        return scheduleNext()
    }

    public mutating func speechDidFinish() -> Action {
        guard isSpeaking else { return .none }
        isSpeaking = false
        return scheduleNext()
    }

    public mutating func interrupt() {
        queued.removeAll()
        isSpeaking = false
        inputFinished = true
        completionReported = true
    }

    private mutating func scheduleNext() -> Action {
        guard !isSpeaking else { return .none }
        if !queued.isEmpty {
            isSpeaking = true
            return .speak(queued.removeFirst())
        }
        if inputFinished, !completionReported {
            completionReported = true
            return .finished
        }
        return .none
    }
}
