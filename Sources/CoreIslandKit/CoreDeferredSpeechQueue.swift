/// Bounded FIFO for voice-origin mission completions that arrive while the
/// user or Core already owns the conversational audio channel.
public struct CoreDeferredSpeechQueue: Equatable, Sendable {
    private let capacity: Int
    private var entries: [String] = []

    public init(capacity: Int = 3) {
        self.capacity = max(1, capacity)
    }

    public var isEmpty: Bool { entries.isEmpty }
    public var count: Int { entries.count }

    @discardableResult
    public mutating func enqueue(_ text: String) -> Bool {
        let output = text
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        guard !output.isEmpty else { return false }
        guard !entries.contains(where: { normalized($0) == normalized(output) }) else {
            return false
        }
        entries.append(output)
        if entries.count > capacity {
            entries.removeFirst(entries.count - capacity)
        }
        return true
    }

    public mutating func dequeue() -> String? {
        guard !entries.isEmpty else { return nil }
        return entries.removeFirst()
    }

    public mutating func removeAll() {
        entries.removeAll(keepingCapacity: true)
    }

    private func normalized(_ text: String) -> String {
        text.lowercased()
    }
}
