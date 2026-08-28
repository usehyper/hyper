import Testing
@testable import CoreIslandKit

@Suite("Core speech stream buffer")
struct CoreSpeechStreamBufferTests {
    @Test("emits completed sentences while retaining an incomplete tail")
    func streamsSentences() {
        var buffer = CoreSpeechStreamBuffer()
        #expect(buffer.append("Core is working. Next sen") == ["Core is working."])
        #expect(buffer.append("tence is ready! Still typing") == ["Next sentence is ready!"])
        #expect(buffer.finish() == "Still typing")
    }

    @Test("does not split a sentence until the following delimiter arrives")
    func waitsForDelimiter() {
        var buffer = CoreSpeechStreamBuffer()
        #expect(buffer.append("One sentence.").isEmpty)
        #expect(buffer.append(" Another") == ["One sentence."])
        #expect(buffer.finish() == "Another")
    }

    @Test("keeps abbreviations and initials inside the spoken phrase")
    func preservesAbbreviations() {
        var buffer = CoreSpeechStreamBuffer()
        #expect(buffer.append("Core can use tools, e.g. Calendar. R. McElvenny approved it. Next") == [
            "Core can use tools, e.g. Calendar.",
            "R. McElvenny approved it.",
        ])
        #expect(buffer.finish() == "Next")
    }

    @Test("does not split a decimal across streamed tokens")
    func preservesDecimals() {
        var buffer = CoreSpeechStreamBuffer()
        #expect(buffer.append("The model is Qwen 3.").isEmpty)
        #expect(buffer.append("8 and it is ready. Continue") == ["The model is Qwen 3.8 and it is ready."])
        #expect(buffer.finish() == "Continue")
    }

    @Test("accepts punctuation as the first streamed character")
    func punctuationFirst() {
        var buffer = CoreSpeechStreamBuffer()
        #expect(buffer.append(". Next") == ["."])
        #expect(buffer.finish() == "Next")
    }
}
