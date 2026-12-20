import Foundation

/// A sound's level for the waveforms (#274): the RMS of its samples mapped from -55...-12 dBFS to 0...1. One mapping for
/// the dictation pill and the meeting bar.
public enum AudioLevel {
    public static func level(of samples: UnsafeBufferPointer<Float>) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Float = 0
        for sample in samples { sum += sample * sample }
        let rms = (sum / Float(samples.count)).squareRoot()
        let decibels = 20 * log10(max(rms, 1e-7))
        return min(max((decibels + 55) / 43, 0), 1)
    }

    public static func level(of samples: [Float]) -> Float {
        samples.withUnsafeBufferPointer { level(of: $0) }
    }
}
