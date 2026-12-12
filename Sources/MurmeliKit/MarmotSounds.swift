import Foundation

/// Murmeli's own sounds (#150, D-77), made in code: a short, soft click when a dictation starts, a lower one when it
/// stops, and two low clicks for an error. The owner chose clicks over whistles and tones on 2026-12-12, because
/// they go unnoticed in everyday use. Original work, so no recording or outside sound is bundled.
public enum MarmotSounds {
    public enum Kind: String, CaseIterable, Sendable {
        case start, stop, error
    }

    /// One click: a sine at `frequency` Hz with a 1 ms attack and a fast exponential decay, faded out at its end.
    public struct Click: Equatable, Sendable {
        public var frequency: Double
        public var duration: Double
        /// The decay's time constant in seconds: the smaller, the drier the click.
        public var decay: Double
    }

    /// The clicks of one sound, with `gap` seconds of silence between them.
    public struct Voice: Equatable, Sendable {
        public var clicks: [Click]
        public var gap: Double
    }

    public static let sampleRate = 44_100.0
    /// The peak of every sound. Played at `volume`, it lands at about 0.09 of full scale, the level today's system
    /// sounds reach at their volumes (Morse 0.094, Pop 0.084, Basso 0.083; measured 2026-12-11).
    public static let peak = 0.3
    public static let volume: Float = 0.3
    private static let attack = 0.001
    private static let fadeOut = 0.008

    public static func voice(_ kind: Kind) -> Voice {
        switch kind {
        // "Listening": one bright click.
        case .start: Voice(clicks: [Click(frequency: 1_200, duration: 0.04, decay: 0.006)], gap: 0)
        // "Done listening": one lower click.
        case .stop: Voice(clicks: [Click(frequency: 800, duration: 0.04, decay: 0.006)], gap: 0)
        // Something went wrong: two low, slightly longer clicks, far from the other two (#13).
        case .error: Voice(clicks: [Click(frequency: 500, duration: 0.05, decay: 0.01),
                                    Click(frequency: 500, duration: 0.05, decay: 0.01)], gap: 0.07)
        }
    }

    /// The sound as samples from -1 to 1 at `sampleRate`, its loudest sample at `peak`.
    public static func samples(_ kind: Kind) -> [Float] {
        let voice = voice(kind)
        var out: [Float] = []
        for (index, click) in voice.clicks.enumerated() {
            if index > 0 { out += [Float](repeating: 0, count: Int(voice.gap * sampleRate)) }
            let count = Int(click.duration * sampleRate)
            for sample in 0..<count {
                let t = Double(sample) / sampleRate
                let left = Double(count - 1 - sample) / sampleRate
                let envelope = min(1, t / attack) * exp(-t / click.decay) * min(1, left / fadeOut)
                out.append(Float(sin(2 * .pi * click.frequency * t) * envelope))
            }
        }
        let loudest = out.map { abs($0) }.max() ?? 1
        let scale = loudest > 0 ? Float(peak) / loudest : 0
        return out.map { $0 * scale }
    }

    /// How long the sound plays, in seconds.
    public static func duration(_ kind: Kind) -> TimeInterval {
        let voice = voice(kind)
        return voice.clicks.map(\.duration).reduce(0, +) + voice.gap * Double(max(voice.clicks.count - 1, 0))
    }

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
