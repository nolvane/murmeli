import AppKit

/// Smoothed microphone level plus a short history that the waveform ripples outward from the centre, for the dictation
/// pill and the meeting bar (#274).
@MainActor
final class LevelMeter {
    static let historyLength = 13

    private(set) var smoothed: CGFloat = 0
    private(set) var history = [CGFloat](repeating: 0, count: LevelMeter.historyLength)

    func push(_ level: Float) {
        let value = CGFloat(level)
        // Fast attack, slower release, so syllables pop and pauses settle.
        smoothed = value > smoothed ? smoothed + (value - smoothed) * 0.6 : smoothed * 0.86 + value * 0.14
        history.removeLast()
        history.insert(smoothed, at: 0)
    }

    func reset() {
        smoothed = 0
        history = [CGFloat](repeating: 0, count: Self.historyLength)
    }
}
