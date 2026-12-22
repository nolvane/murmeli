import Foundation

/// How long the message after a delete stays (#216, D-114): 8 seconds with Undo, 1.8 without, and as long as the pointer is
/// on it or the keyboard in it.
public struct UndoMessageClock: Equatable, Sendable {
    public static let withUndo: TimeInterval = 8
    public static let plain: TimeInterval = 1.8

    private var left: TimeInterval
    /// Since when the time runs; nil while the message is held.
    private var since: Date?

    public init(hasUndo: Bool, now: Date) {
        left = hasUndo ? Self.withUndo : Self.plain
        since = now
    }

    /// A message without Undo that takes longer to read (#290).
    public init(seconds: TimeInterval, now: Date) {
        left = seconds
        since = now
    }

    public var isHeld: Bool { since == nil }

    /// The pointer or the keyboard came: the time stops.
    public mutating func hold(now: Date) {
        guard let since else { return }
        left = max(0, left - max(0, now.timeIntervalSince(since)))
        self.since = nil
    }

    /// The pointer and the keyboard are gone: the rest of the time runs, at least a second of it, so the message doesn't go in
    /// the moment the pointer leaves it.
    public mutating func release(now: Date) {
        guard since == nil else { return }
        left = max(1, left)
        since = now
    }

    /// Seconds until the message goes; nil while it is held.
    public func remaining(now: Date) -> TimeInterval? {
        since.map { max(0, left - max(0, now.timeIntervalSince($0))) }
    }
}
