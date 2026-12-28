import Foundation
import Testing
@testable import MurmeliKit

@Suite("Modifier key holds", .timeLimit(.minutes(1)))
struct ModifierHoldTrackerTests {
    private static let talk = ModifierKey.rightOption, translate = ModifierKey.rightCommand
    private static let talkFlags = Shortcut.Modifiers.option.rawValue | ModifierKey.rightOption.deviceMask
    private static let bothFlags = talkFlags | Shortcut.Modifiers.command.rawValue | ModifierKey.rightCommand.deviceMask

    private func change(_ tracker: inout ModifierHoldTracker, _ key: ModifierKey, _ flags: UInt, after seconds: Double = 0)
        -> [ModifierHoldTracker.Action] {
        tracker.flagsChanged(key: Self.talk, companion: Self.translate, keyCode: key.rawValue, rawFlags: flags,
                             at: Date(timeIntervalSince1970: seconds))
    }

    @Test("The translate key joining the hold, also late, translates; its release changes nothing (D-160)")
    func companionJoins() {
        var tracker = ModifierHoldTracker(role: .pushToTalk)
        #expect(change(&tracker, Self.talk, Self.talkFlags) == [.pushToTalkDown])
        #expect(change(&tracker, Self.translate, Self.bothFlags, after: 5) == [.pushToTalkTranslate])
        #expect(change(&tracker, Self.translate, Self.talkFlags, after: 6) == [])
        #expect(change(&tracker, Self.talk, 0, after: 7) == [.pushToTalkUp])
    }

    @Test("The translate key held first translates from the start (D-160)")
    func companionFirst() {
        var tracker = ModifierHoldTracker(role: .pushToTalk)
        let alone = Shortcut.Modifiers.command.rawValue | ModifierKey.rightCommand.deviceMask
        #expect(change(&tracker, Self.translate, alone) == [])
        #expect(change(&tracker, Self.talk, Self.bothFlags) == [.pushToTalkDown, .pushToTalkTranslate])
    }

    @Test("A third key with both held still cancels, and the other side's key is no translate key (D-160)")
    func companionWithShortcut() {
        var tracker = ModifierHoldTracker(role: .pushToTalk)
        _ = change(&tracker, Self.talk, Self.talkFlags)
        let shifted = Self.bothFlags | Shortcut.Modifiers.shift.rawValue | ModifierKey.leftShift.deviceMask
        #expect(change(&tracker, Self.translate, shifted) == [.pushToTalkCancelled])
        var other = ModifierHoldTracker(role: .pushToTalk)
        _ = change(&other, Self.talk, Self.talkFlags)
        let left = Self.talkFlags | Shortcut.Modifiers.command.rawValue | ModifierKey.leftCommand.deviceMask
        #expect(change(&other, .leftCommand, left) == [.pushToTalkCancelled])
    }

    private let key = ModifierKey.rightOption
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)
    /// Raw flags with right ⌥ held.
    private var down: UInt { Shortcut.Modifiers.option.rawValue | key.deviceMask }

    @Test("Press and release of push to talk start and stop a dictation")
    func pressAndRelease() {
        var tracker = ModifierHoldTracker(role: .pushToTalk)
        #expect(tracker.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: down, at: start) == [.pushToTalkDown])
        #expect(tracker.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: 0, at: start + 2) == [.pushToTalkUp])
    }

    @Test("A press after a missed release starts a dictation at once (#11)")
    func missedReleaseCountsAsNewPress() {
        var tracker = ModifierHoldTracker(role: .pushToTalk)
        _ = tracker.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: down, at: start)
        // The release never arrived (screen locked, secure input). Much later the key is pressed again.
        #expect(tracker.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: down, at: start + 3_600)
            == [.pushToTalkDown])
        #expect(tracker.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: 0, at: start + 3_602) == [.pushToTalkUp])
    }

    @Test("A reset forgets a stuck hold, so the next press counts")
    func resetClearsStuckHold() {
        var tracker = ModifierHoldTracker(role: .pushToTalk)
        _ = tracker.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: down, at: start)
        tracker.reset()
        #expect(!tracker.isDown)
        #expect(tracker.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: 0, at: start + 1).isEmpty)
        #expect(tracker.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: down, at: start + 2) == [.pushToTalkDown])
    }

    @Test("A quick tap toggles hands-free, a long hold does not")
    func toggleTap() {
        var tracker = ModifierHoldTracker(role: .toggle)
        #expect(tracker.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: down, at: start).isEmpty)
        #expect(tracker.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: 0, at: start + 0.2) == [.toggle])
        _ = tracker.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: down, at: start + 5)
        #expect(tracker.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: 0, at: start + 6).isEmpty)
    }

    @Test("A hands-free tap after a missed release still toggles")
    func toggleAfterMissedRelease() {
        var tracker = ModifierHoldTracker(role: .toggle)
        _ = tracker.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: down, at: start)
        _ = tracker.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: down, at: start + 600)
        #expect(tracker.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: 0, at: start + 600.2) == [.toggle])
    }

    @Test("Another modifier joining in cancels an early push to talk")
    func otherModifierInterrupts() {
        var tracker = ModifierHoldTracker(role: .pushToTalk)
        _ = tracker.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: down, at: start)
        let withCommand = down | Shortcut.Modifiers.command.rawValue | ModifierKey.leftCommand.deviceMask
        #expect(tracker.flagsChanged(key: key, keyCode: ModifierKey.leftCommand.rawValue, rawFlags: withCommand,
                                     at: start + 0.2) == [.pushToTalkCancelled])
        #expect(tracker.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: 0, at: start + 0.4).isEmpty)
    }

    @Test("Typing a key soon after pressing cancels push to talk, later keys don't")
    func keyDownInterrupts() {
        var early = ModifierHoldTracker(role: .pushToTalk)
        _ = early.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: down, at: start)
        #expect(early.keyDown(at: start + 0.3) == [.pushToTalkCancelled])

        var late = ModifierHoldTracker(role: .pushToTalk)
        _ = late.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: down, at: start)
        #expect(late.keyDown(at: start + 2).isEmpty)
        #expect(late.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: 0, at: start + 3) == [.pushToTalkUp])
    }

    @Test("A key typed after the translate key cancels early, and leaves a later hold a translation (#305)")
    func keyDownAfterCompanion() {
        let both = down | Shortcut.Modifiers.shift.rawValue | ModifierKey.leftShift.deviceMask
        for (seconds, action) in [(0.5, [.pushToTalkCancelled]), (1.5, [])] as [(TimeInterval, [ModifierHoldTracker.Action])] {
            var tracker = ModifierHoldTracker(role: .pushToTalk)
            _ = tracker.flagsChanged(key: key, companion: .leftShift, keyCode: key.rawValue, rawFlags: down, at: start)
            #expect(tracker.flagsChanged(key: key, companion: .leftShift, keyCode: ModifierKey.leftShift.rawValue, rawFlags: both,
                                         at: start + 0.2) == [.pushToTalkTranslate])
            #expect(tracker.keyDown(at: start + seconds) == action)
            #expect(tracker.flagsChanged(key: key, companion: .leftShift, keyCode: key.rawValue, rawFlags: 0, at: start + 2)
                == (action.isEmpty ? [.pushToTalkUp] : []))
        }
    }

    @Test("A press together with another modifier is no dictation")
    func pressWithOtherModifierIgnored() {
        var tracker = ModifierHoldTracker(role: .pushToTalk)
        let withShift = down | Shortcut.Modifiers.shift.rawValue
        #expect(tracker.flagsChanged(key: key, keyCode: key.rawValue, rawFlags: withShift, at: start).isEmpty)
        #expect(!tracker.isDown)
    }
}
