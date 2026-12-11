import Foundation

/// Murmeli's own sounds (#150, D-77), drawn in code like the marmot: a rising whistle when a dictation starts, a
/// falling one when it stops, and a low, soft two-note tone for an error. Short, quiet and original work, so no
/// recording or outside sound is bundled.
public enum MarmotSounds {
    public enum Kind: String, CaseIterable, Sendable {
        case start, stop, error
    }

    /// One whistle or tone: a glide from `from` to `to` Hz with a soft attack and release, a little vibrato and a
    /// weak second harmonic, so it sounds round, not like a beep.
    public struct Voice: Equatable, Sendable {
        public var from: Double
        public var to: Double
        public var duration: Double
        public var attack: Double
        public var release: Double
        public var vibratoDepth: Double
        public var harmonic: Double
        /// A second note after the first (the error's step down), or none.
        public var secondNote: Double?
    }

    public static let sampleRate = 44_100.0
    /// The peak of every sound. Played at `volume`, it lands at about 0.09 of full scale, the level today's system
    /// sounds reach at their volumes (Morse 0.094, Pop 0.084, Basso 0.083; measured 2026-12-11).
    public static let peak = 0.3
    public static let volume: Float = 0.3

    public static func voice(_ kind: Kind) -> Voice {
        switch kind {
        // "Listening": a short marmot whistle going up.
        case .start: Voice(from: 1_500, to: 2_300, duration: 0.2, attack: 0.012, release: 0.07, vibratoDepth: 0.012,
                           harmonic: 0.12, secondNote: nil)
        // "Done listening": the same whistle going down.
        case .stop: Voice(from: 2_200, to: 1_450, duration: 0.18, attack: 0.01, release: 0.07, vibratoDepth: 0.012,
                          harmonic: 0.12, secondNote: nil)
        // Something went wrong: two low, soft notes stepping down, far from the whistles (#13).
        case .error: Voice(from: 392, to: 392, duration: 0.34, attack: 0.008, release: 0.09, vibratoDepth: 0,
                           harmonic: 0.35, secondNote: 311)
        }
    }

    /// The sound as samples from -1 to 1 at `sampleRate`, its loudest sample at `peak`.
    public static func samples(_ kind: Kind) -> [Float] {
        let voice = voice(kind)
        let count = Int(voice.duration * sampleRate)
        var out = [Float](repeating: 0, count: count)
        var phase = 0.0
        let split = voice.secondNote == nil ? count : count / 2
        for index in 0..<count {
            let t = Double(index) / sampleRate
            let progress = Double(index) / Double(max(count - 1, 1))
            var frequency: Double
            if let second = voice.secondNote {
                frequency = index < split ? voice.from : second
            } else {
                // An eased glide, as a whistle bends.
                let eased = progress * progress * (3 - 2 * progress)
                frequency = voice.from + (voice.to - voice.from) * eased
            }
            frequency *= 1 + voice.vibratoDepth * sin(2 * .pi * 7 * t)
            phase += 2 * .pi * frequency / sampleRate
            let tone = sin(phase) + voice.harmonic * sin(2 * phase)
            // Each note fades in and out on its own, so the step down has no click.
            let noteStart = index < split ? 0 : split
            let noteEnd = index < split ? split : count
            let local = Double(index - noteStart) / sampleRate
            let left = Double(noteEnd - index) / sampleRate
            let envelope = min(1, local / voice.attack) * min(1, left / voice.release)
            out[index] = Float(tone * envelope)
        }
        let loudest = out.map { abs($0) }.max() ?? 1
        let scale = loudest > 0 ? Float(peak) / loudest : 0
        return out.map { $0 * scale }
    }

    /// How long the sound plays, in seconds.
    public static func duration(_ kind: Kind) -> TimeInterval { voice(kind).duration }

    /// The sound as a 16-bit mono WAV file, for `NSSound(data:)` and for listening to it (`Murmeli sounds`).
    public static func wav(_ kind: Kind) -> Data {
        wav(samples(kind))
    }

    public static func wav(_ samples: [Float]) -> Data {
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let bytes = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36) + bytes)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(sampleRate))
        append(UInt32(sampleRate) * 2)
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        append(bytes)
        for sample in samples {
            append(Int16(max(-1, min(1, sample)) * 32_767))
        }
        return data
    }
}
