import Foundation

/// Whether a piece of a meeting holds something worth transcribing (#262, D-133). The average of a whole piece, up to
/// 30 s, hid quiet or sparse speech, and with the microphone's echo cancellation a quiet room comes in at about
/// -50 dBFS, above a fixed gate. So the piece is measured in 0.1 s windows: it holds sound when its loud windows stand
/// clearly above its own quiet ones (speech has pauses between words, a room's hum does not), or when it is loud
/// throughout.
public enum MeetingSilence {
    /// Below this nothing counts, however it varies (the meeting's gate before D-133).
    static let gateDecibels: Float = -54
    /// How far the loud windows must stand above the quiet ones. A quiet room with echo cancellation measured
    /// -51 dBFS in its quiet windows on the owner's Mac; quiet speech stands 8 dB above that (#262).
    static let contrastDecibels: Float = 8
    /// Loud enough in its quiet windows to count without pauses.
    static let loudDecibels: Float = -40
    static let windowSamples = 1_600

    /// `steadyCounts`: the app's sound, taken straight from the app with no room in it, also counts when it is steady
    /// above the gate (a voice over music in a call), as before D-133.
    public static func hasSpeech(_ samples: [Float], steadyCounts: Bool = false) -> Bool {
        guard !samples.isEmpty else { return false }
        if steadyCounts {
            var sum: Float = 0
            for sample in samples { sum += sample * sample }
            if decibels(sum / Float(samples.count)) > gateDecibels { return true }
        }
        var windows: [Float] = []
        var start = 0
        while start < samples.count {
            let end = min(start + windowSamples, samples.count)
            var sum: Float = 0
            for index in start..<end { sum += samples[index] * samples[index] }
            windows.append(decibels(sum / Float(end - start)))
            start = end
        }
        let sorted = windows.sorted()
        // Under half a second (a short turn of speaker separation) has too few windows to compare: its loudest
        // window above the gate is enough.
        if sorted.count < 5 { return sorted[sorted.count - 1] > gateDecibels }
        // The third loudest window, so a single click or knock is not taken for speech.
        let loud = sorted[max(0, sorted.count - 3)]
        let quiet = sorted[sorted.count / 5]
        // Loud even in its quiet windows: talking without pauses, or a loud call.
        if quiet >= loudDecibels { return true }
        return loud > gateDecibels && loud - quiet >= contrastDecibels
    }

    private static func decibels(_ meanSquare: Float) -> Float {
        10 * log10(max(meanSquare, 1e-14))
    }
}
