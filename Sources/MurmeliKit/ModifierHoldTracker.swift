import Foundation

/// Follows one modifier key used on its own as a shortcut (right ⌥, fn) through its flag-changed
/// and key-down events, and says what the shortcut does.
public struct ModifierHoldTracker: Sendable {

    public enum Role: Sendable {
        case pushToTalk
        case toggle
    }

    public enum Action: Equatable, Sendable {
        case pushToTalkDown
        case pushToTalkUp
        /// The hold turned out to be part of another shortcut (e.g. ⌥G for @).
        case pushToTalkCancelled
        case toggle
    }

    /// A hold of the push-to-talk key counts as "typing a shortcut" only this long;
    /// later key presses don't stop the dictation.
    public static let interruptWindow: TimeInterval = 1.0
    /// A tap of a modifier-only toggle must be shorter than this.
    public static let tapThreshold: TimeInterval = 0.5

    public let role: Role
    public private(set) var isDown = false
    private var since = Date.distantPast
    private var interrupted = false

    public init(role: Role) {
        self.role = role
    }

    /// Forgets the current hold, e.g. after the Mac woke up, when a release may have been missed.
    public mutating func reset() {
        isDown = false
        since = .distantPast
        interrupted = false
    }

    /// A modifier key changed. `keyCode` is the key that changed, `rawFlags` all modifiers now held.
    public mutating func flagsChanged(key: ModifierKey, keyCode: UInt16, rawFlags: UInt, at now: Date) -> [Action] {
        guard keyCode == key.rawValue else {
            // Another modifier joined in: this is a regular shortcut such as ⌥⌘X.
            return interrupt(at: now)
        }
        if key.isDown(inRawFlags: rawFlags) {
            guard key.otherModifiers(inRawFlags: rawFlags).isEmpty else { return [] }
            // A press while the key still counts as held means its release never arrived (the screen was
            // locked, or secure input took it). A key can't go down twice, so this is a new press (#11).
            isDown = true
            since = now
            interrupted = false
            return role == .pushToTalk ? [.pushToTalkDown] : []
        }
        guard isDown else { return [] }
        isDown = false
        guard !interrupted else { return [] }
        switch role {
        case .pushToTalk:
            return [.pushToTalkUp]
        case .toggle:
            return now.timeIntervalSince(since) < Self.tapThreshold ? [.toggle] : []
        }
    }

    /// A regular key was typed.
    public mutating func keyDown(at now: Date) -> [Action] {
        interrupt(at: now)
    }

    private mutating func interrupt(at now: Date) -> [Action] {
        guard isDown, !interrupted else { return [] }
        if role == .pushToTalk {
            guard now.timeIntervalSince(since) < Self.interruptWindow else { return [] }
            interrupted = true
            return [.pushToTalkCancelled]
        }
        interrupted = true
        return []
    }
}
