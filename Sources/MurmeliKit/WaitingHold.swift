import Foundation

/// Push-to-talk pressed while the last dictation is still being written (#283, D-149): the press waits, and the recording
/// starts as soon as Murmeli is free, if the key is still held then.
public struct WaitingHold: Sendable {
    public private(set) var isWaiting = false

    /// The waiting press is to be translated (D-160).
    public private(set) var translates = false

    public init() {}

    /// The key went down while Murmeli was busy.
    public mutating func pressed() {
        isWaiting = true
        translates = false
    }

    /// The translate key joined the waiting press.
    public mutating func translate() {
        if isWaiting { translates = true }
    }

    /// The key came up. True when a press was waiting: nothing was recorded, so the pill says why.
    public mutating func released() -> Bool { take() }

    /// The hold became another shortcut (⌥G), or the screen locked: nothing starts and nothing is said.
    public mutating func forget() { isWaiting = false }

    /// The last dictation is done. True when the key is still held: start recording.
    public mutating func take() -> Bool {
        defer { isWaiting = false }
        return isWaiting
    }
}

/// When the word boost's model is tried again after a failed download (#283, D-149): at a key press, never by a timer.
public enum WordBoostRetry {
    public static let pause: TimeInterval = 60

    public static func isDue(failed: Bool, lastTry: Date, now: Date) -> Bool {
        // A clock set back must not stop the tries for good.
        failed && abs(now.timeIntervalSince(lastTry)) >= pause
    }
}
