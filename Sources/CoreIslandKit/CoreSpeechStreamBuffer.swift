import Foundation

public struct CoreSpeechStreamBuffer: Sendable {
    private var buffer = ""

    public init() {}

    public mutating func append(_ delta: String) -> [String] {
        buffer += delta
        return drainCompletedSentences()
    }

    public mutating func finish() -> String? {
        let remainder = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        buffer = ""
        return remainder.isEmpty ? nil : remainder
    }

    private mutating func drainCompletedSentences() -> [String] {
        var sentences: [String] = []

        while let boundary = nextBoundary() {
            let end = buffer.index(after: boundary)
            let sentence = buffer[..<end].trimmingCharacters(in: .whitespacesAndNewlines)
            buffer.removeSubrange(..<end)
            if !sentence.isEmpty {
                sentences.append(sentence)
            }
        }

        return sentences
    }

    private func nextBoundary() -> String.Index? {
        var index = buffer.startIndex
        while index < buffer.endIndex {
            let character = buffer[index]
            if character == "\n" {
                return index
            }
            if character == "." || character == "?" || character == "!" {
                let next = buffer.index(after: index)
                if next < buffer.endIndex,
                   buffer[next].isWhitespace,
                   isSentenceBoundary(at: index) {
                    return index
                }
            }
            index = buffer.index(after: index)
        }
        return nil
    }

    private func isSentenceBoundary(at punctuation: String.Index) -> Bool {
        guard buffer[punctuation] == "." else { return true }

        guard punctuation != buffer.startIndex else { return true }

        let previous = buffer.index(before: punctuation)
        let next = buffer.index(after: punctuation)
        if buffer[previous].isNumber,
           next < buffer.endIndex,
           buffer[next].isNumber {
            return false
        }

        let tokenStart = buffer[..<punctuation].lastIndex(where: { $0.isWhitespace })
            .map { buffer.index(after: $0) } ?? buffer.startIndex
        let token = buffer[tokenStart...punctuation]
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let abbreviations: Set<String> = [
            "e.g.", "i.e.", "mr.", "mrs.", "ms.", "dr.", "prof.", "sr.", "jr.",
            "vs.", "etc.", "approx.", "dept.", "inc.", "st.", "no.",
        ]
        if abbreviations.contains(token) { return false }

        // A single capital followed by a period is usually an initial. Waiting
        // for more text produces a natural phrase rather than speaking initials
        // as separate one-character sentences.
        let stem = token.dropLast()
        if stem.count == 1, stem.first?.isLetter == true { return false }

        return true
    }
}
