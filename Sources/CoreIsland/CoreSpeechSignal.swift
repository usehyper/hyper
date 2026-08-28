import Foundation

/// A lightweight, speech-timed control signal for the visual voice surface.
/// Values are driven by NSSpeechSynthesizer's real phoneme callbacks, so the
/// visual attack and decay follow the words Core is actually speaking.
struct CoreSpeechSignal: Equatable, Sendable {
    let level: Double
    let low: Double
    let mid: Double
    let high: Double
    let presence: Double

    static let resting = CoreSpeechSignal(
        level: 0.08,
        low: 0.10,
        mid: 0.08,
        high: 0.06,
        presence: 0.08
    )

    static let starting = CoreSpeechSignal(
        level: 0.34,
        low: 0.40,
        mid: 0.30,
        high: 0.20,
        presence: 0.32
    )

    static let preview = CoreSpeechSignal(
        level: 0.82,
        low: 0.76,
        mid: 0.88,
        high: 0.68,
        presence: 0.92
    )

    /// Converts real microphone samples into a compact three-band signal.
    /// Two one-pole filters split the input into low, mid, and high energy
    /// without allocating or running an FFT on AVAudioEngine's realtime queue.
    nonisolated static func microphone(
        samples: UnsafePointer<Float>,
        count: Int,
        sampleRate: Double
    ) -> CoreSpeechSignal {
        guard count > 0, sampleRate > 0 else { return .resting }

        let lowAlpha = onePoleAlpha(cutoff: 260, sampleRate: sampleRate)
        let midAlpha = onePoleAlpha(cutoff: 2_200, sampleRate: sampleRate)
        var lowPass: Float = 0
        var midPass: Float = 0
        var totalEnergy: Float = 0
        var lowEnergy: Float = 0
        var midEnergy: Float = 0
        var highEnergy: Float = 0

        for index in 0..<count {
            let sample = samples[index]
            lowPass += lowAlpha * (sample - lowPass)
            midPass += midAlpha * (sample - midPass)
            let low = lowPass
            let mid = midPass - lowPass
            let high = sample - midPass
            totalEnergy += sample * sample
            lowEnergy += low * low
            midEnergy += mid * mid
            highEnergy += high * high
        }

        let divisor = Float(count)
        let level = normalizedPower(sqrt(totalEnergy / divisor))
        let low = normalizedPower(sqrt(lowEnergy / divisor))
        let mid = normalizedPower(sqrt(midEnergy / divisor))
        let high = normalizedPower(sqrt(highEnergy / divisor))
        let presence = min(1, level * 0.58 + mid * 0.30 + high * 0.12)

        return CoreSpeechSignal(
            level: max(0.025, level),
            low: max(0.02, low),
            mid: max(0.02, mid),
            high: max(0.02, high),
            presence: max(0.025, presence)
        )
    }

    private nonisolated static func onePoleAlpha(
        cutoff: Double,
        sampleRate: Double
    ) -> Float {
        Float(1 - exp(-2 * Double.pi * cutoff / sampleRate))
    }

    private nonisolated static func normalizedPower(_ rms: Float) -> Double {
        let decibels = max(-72, 20 * log10(max(rms, 0.000_025)))
        let normalized = (Double(decibels) + 58) / 46
        return min(1, max(0, normalized))
    }

    static func phoneme(opcode: Int16, sequence: Int) -> CoreSpeechSignal {
        // The legacy speech manager supplies a stable opcode for every actual
        // phoneme. Project that code into four deterministic bands; the event
        // timing is the voice timing, not an unrelated animation clock.
        let code = Double(UInt16(bitPattern: opcode))
        let step = Double(sequence)
        let low = 0.38 + 0.62 * abs(sin(code * 0.071 + step * 0.11))
        let mid = 0.34 + 0.66 * abs(sin(code * 0.113 + step * 0.17 + 0.8))
        let high = 0.24 + 0.76 * abs(sin(code * 0.173 + step * 0.23 + 1.7))
        let presence = 0.42 + 0.58 * abs(sin(code * 0.137 + step * 0.07 + 2.4))
        let level = min(1, 0.46 + low * 0.20 + mid * 0.18 + presence * 0.16)
        return CoreSpeechSignal(
            level: level,
            low: low,
            mid: mid,
            high: high,
            presence: presence
        )
    }

    /// Premium system voices do not all emit phoneme callbacks consistently.
    /// Word callbacks are still aligned to the voice engine's actual playback,
    /// so use the spoken word's shape to keep the field alive between any
    /// available phoneme events instead of falling back to an unrelated timer.
    static func word(_ value: String, sequence: Int) -> CoreSpeechSignal {
        let scalars = value.lowercased().unicodeScalars
        let count = max(1, scalars.count)
        let vowels = scalars.filter { "aeiouy".unicodeScalars.contains($0) }.count
        let bright = scalars.filter { "stfkpxzch".unicodeScalars.contains($0) }.count
        let voiced = Double(vowels) / Double(count)
        let brightness = Double(bright) / Double(count)
        let length = min(1, Double(count) / 11)
        let cadence = 0.5 + 0.5 * sin(Double(sequence) * 0.91)

        return CoreSpeechSignal(
            level: min(1, 0.48 + length * 0.28 + cadence * 0.18),
            low: min(1, 0.30 + voiced * 0.52 + length * 0.12),
            mid: min(1, 0.38 + voiced * 0.26 + cadence * 0.30),
            high: min(1, 0.24 + brightness * 0.60 + cadence * 0.18),
            presence: min(1, 0.46 + length * 0.36 + voiced * 0.14)
        )
    }
}
