import Foundation
import Testing
@testable import MurmeliKit

@Suite("Undo message", .timeLimit(.minutes(1)))
struct UndoMessageClockTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func after(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    @Test("Stays 8 seconds with Undo, 1.8 without")
    func times() {
        let undo = UndoMessageClock(hasUndo: true, now: start)
        #expect(undo.remaining(now: start) == 8)
        #expect(undo.remaining(now: after(5)) == 3)
        #expect(undo.remaining(now: after(20)) == 0)
        #expect(UndoMessageClock(hasUndo: false, now: start).remaining(now: start) == 1.8)
    }

    @Test("Waits while it is held, and goes on with what was left")
    func held() {
        var clock = UndoMessageClock(hasUndo: true, now: start)
        clock.hold(now: after(3))
        #expect(clock.isHeld)
        #expect(clock.remaining(now: after(60)) == nil)
        // Held twice (pointer, then keyboard): the time taken counts once.
        clock.hold(now: after(61))
        clock.release(now: after(100))
        #expect(clock.remaining(now: after(100)) == 5)
        #expect(clock.remaining(now: after(105)) == 0)
    }

    @Test("Never goes in the moment the pointer leaves it")
    func lastSecond() {
        var clock = UndoMessageClock(hasUndo: true, now: start)
        clock.hold(now: after(7.9))
        clock.release(now: after(30))
        #expect(clock.remaining(now: after(30)) == 1)
        // A release without a hold changes nothing.
        clock.release(now: after(30.5))
        #expect(clock.remaining(now: after(30.5)) == 0.5)
    }
}
