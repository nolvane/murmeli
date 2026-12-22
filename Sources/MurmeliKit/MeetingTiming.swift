import Foundation

/// Keeps both sides of a meeting on the meeting's clock (#282, D-144). A source's time is what it delivered, so whenever it
/// delivers nothing (the app's sound starts later, a microphone restarts) everything after it would be too early.
public enum MeetingTiming {
    /// Behind by less than this is only sound on its way.
    static let tolerance = 0.5
    /// Behind by this much, a piece under way is ended at once instead of at its next pause.
    static let large = 2.0

    /// How many seconds a source has to be moved on by, nil when it is in step.
    /// - Parameters:
    ///   - clock: the meeting's seconds, pauses left out.
    ///   - cut: the source's seconds already cut into pieces.
    ///   - waiting: samples (16 kHz) delivered and not cut yet.
    ///   - atCut: a piece just ended or nothing waits, so moving on splits no word.
    public static func gap(clock: Double, cut: Double, waiting: Int, atCut: Bool) -> Double? {
        let behind = clock - cut - Double(waiting) / 16_000
        return behind >= (atCut || waiting == 0 ? tolerance : large) ? behind : nil
    }
}
