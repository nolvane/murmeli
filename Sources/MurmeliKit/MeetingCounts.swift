import Foundation

/// What a meeting did with its sound, logged once when it ends (#262, D-133): counts only, never text or a file name,
/// so an empty meeting can be explained afterwards from the Mac's log.
public struct MeetingCounts: Equatable, Sendable {
    public var secondsMe: Double = 0
    public var secondsOthers: Double = 0
    /// Pieces cut from both sources.
    public var pieces = 0
    /// Pieces not transcribed because they held no speech.
    public var silent = 0
    /// Pieces the model turned into no words.
    public var empty = 0
    public var failed = 0
    public var microphoneChannels = 0
    public var echoCancellation = false

    public init() {}

    public var logLine: String {
        String(format: "Meeting sound: me %.0f s, others %.0f s, %d pieces, %d silent, %d empty, %d failed, microphone %d ch, echo cancellation %@",
               secondsMe, secondsOthers, pieces, silent, empty, failed, microphoneChannels, echoCancellation ? "on" : "off")
    }
}

/// Why a meeting with no transcript ended so (#262, D-133).
public enum MeetingEmptyReason: Equatable, Sendable {
    /// Room silence on every source: "Nothing was said."
    case nothingSaid
    /// The microphone (and the app, when one was recorded) sent only exact silence.
    case noMicrophoneSound
    /// Sound was heard, but the model made out no words.
    case noWords

    /// `microphoneHeard`/`appHeard`: anything above exact silence came in (`appHeard` nil when no app was recorded).
    public static func reason(microphoneHeard: Bool, appHeard: Bool?, counts: MeetingCounts) -> MeetingEmptyReason {
        if !microphoneHeard, appHeard != true { return .noMicrophoneSound }
        if counts.empty > 0 { return .noWords }
        return .nothingSaid
    }
}
