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
}
