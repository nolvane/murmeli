import Foundation
import MurmeliKit
import Testing

/// #275 (D-139): a meeting's pieces end at the first pause after `earliestSeconds`, at most `pieceSeconds` long as before.
@Suite("Meeting pieces cut at the first pause")
struct EarlyCutTests {
    let rate = 16_000.0

    /// Speech as a loud tone, a pause as a floor of noise.
    func audio(_ parts: [(seconds: Double, loud: Bool)], floor: Float = 0) -> [Float] {
        var out: [Float] = []
        for part in parts {
            let count = Int(part.seconds * rate)
            for index in 0..<count {
                let tone = part.loud ? 0.2 * Float(sin(Double(out.count + index) * 0.07)) : 0
                let noise = floor * Float(sin(Double(out.count + index) * 1.3))
                out.append(tone + noise)
            }
        }
        return out
    }

    func pieces(_ samples: [Float], earliest: Double?, chunk: Int = 8_000) -> [[Float]] {
        var cutter = PieceCutter(pieceSeconds: 30, searchSeconds: 6, earliestSeconds: earliest)
        var out: [[Float]] = []
        var start = 0
        while start < samples.count {
            out += cutter.add(Array(samples[start..<min(samples.count, start + chunk)]))
            start += chunk
        }
        if let rest = cutter.finish() { out.append(rest) }
        return out
    }

    @Test("A pause after 8 s ends the piece inside the pause, and nothing is lost")
    func cutsAtFirstPause() {
        let samples = audio([(9, true), (0.6, false), (12, true)])
        let parts = pieces(samples, earliest: 8)
        #expect(parts.count == 2)
        let first = Double(parts[0].count) / rate
        #expect(first > 9 && first < 9.6, "first piece \(first) s")
        #expect(parts.flatMap { $0 } == samples)
    }

    @Test("A pause before 8 s doesn't cut; without a later pause the piece goes to 30 s as before")
    func noEarlyPause() {
        let samples = audio([(5, true), (0.6, false), (30, true)])
        let parts = pieces(samples, earliest: 8)
        let first = Double(parts[0].count) / rate
        #expect(first > 24 && first <= 30, "first piece \(first) s")
    }

    @Test("Speech without a pause is cut at 30 s at the latest, never before 8 s")
    func noPause() {
        let samples = audio([(40, true)])
        let parts = pieces(samples, earliest: 8)
        #expect(parts.allSatisfy { Double($0.count) / rate <= 30 })
        #expect(Double(parts[0].count) / rate > 8)
    }

    @Test("A noisy microphone: a pause above silence still counts, measured against the speech")
    func noisyFloor() {
        let samples = audio([(10, true), (0.6, false), (10, true)], floor: 0.01)
        let parts = pieces(samples, earliest: 8)
        let first = Double(parts[0].count) / rate
        #expect(first > 10 && first < 10.6, "first piece \(first) s")
    }

    @Test("Without an earliest cut, pieces are as before")
    func unchanged() {
        let samples = audio([(9, true), (0.6, false), (25, true)])
        let before = pieces(samples, earliest: nil)
        #expect(Double(before[0].count) / rate > 24)
    }

    // MARK: - #282 (D-144): a quiet voice after a loud one is no pause

    /// A voice: a tone that rises and falls four times a second, never fully silent, as speech without a pause.
    func voice(_ seconds: Double, amplitude: Float) -> [Float] {
        (0..<Int(seconds * rate)).map { index in
            let time = Double(index) / rate
            let syllable = 0.35 + 0.65 * abs(sin(time * 2 * .pi * 2))
            return amplitude * Float(syllable) * Float(sin(Double(index) * 0.07))
        }
    }

    func noise(_ seconds: Double, amplitude: Float) -> [Float] {
        var seed: UInt32 = 11
        return (0..<Int(seconds * rate)).map { _ in
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return (Float(seed) / Float(UInt32.max) * 2 - 1) * amplitude
        }
    }

    @Test("A clearly quieter voice after 15 s of a loud one is not cut before the 30 s limit", arguments: [Float(0.04), 0.02, 0.01])
    func quietVoice(amplitude: Float) {
        let samples = voice(15.2, amplitude: 0.4) + voice(20, amplitude: amplitude)
        let parts = pieces(samples, earliest: 15)
        let first = Double(parts[0].count) / rate
        #expect(first >= 24, "cut after \(first) s")
        #expect(parts.allSatisfy { Double($0.count) / rate <= 30 })
        #expect(parts.flatMap { $0 } == samples)
    }

    @Test("A pause between the loud and the quiet voice still ends the piece inside it", arguments: [Float(0), 0.006])
    func pauseBetweenVoices(floor: Float) {
        let gap = noise(0.8, amplitude: floor)
        let speech = voice(16, amplitude: 0.4), quiet = voice(14, amplitude: 0.05)
        let samples = speech + gap + quiet
        let parts = pieces(samples, earliest: 15)
        let first = Double(parts[0].count) / rate
        #expect(first > 16 && first < 16.8, "cut after \(first) s")
        #expect(parts.flatMap { $0 } == samples)
    }

    @Test("In a noisy room a long pause ends the piece before the 30 s limit")
    func longNoisyPause() {
        let samples = voice(16, amplitude: 0.4) + noise(12, amplitude: 0.02) + voice(6, amplitude: 0.4)
        let parts = pieces(samples, earliest: 15)
        let first = Double(parts[0].count) / rate
        #expect(first > 16 && first < 19, "cut after \(first) s")
        #expect(parts.flatMap { $0 } == samples)
    }
}
