import Foundation
import MurmeliKit
import Testing

/// #283 (D-149)
struct WaitingHoldTests {
    @Test("Still held when the last dictation is done: recording starts, once")
    func startsWhenStillHeld() {
        var hold = WaitingHold()
        #expect(!hold.take(), "nothing waits")
        hold.pressed()
        #expect(hold.take())
        #expect(!hold.take())
        #expect(!hold.released(), "the release of the recording that started says nothing")
    }

    @Test("Released earlier: said once, and nothing starts")
    func releasedEarlier() {
        var hold = WaitingHold()
        hold.pressed()
        #expect(hold.released())
        #expect(!hold.released())
        #expect(!hold.take())
    }

    @Test("A lock or another shortcut forgets the press without a word")
    func forgotten() {
        var hold = WaitingHold()
        hold.pressed()
        hold.forget()
        #expect(!hold.released())
        #expect(!hold.take())
    }

    @Test("The word boost is tried again only after a failure and a minute", arguments: [
        (true, 59.0, false), (true, 60.0, true), (true, 3_600.0, true), (true, -3_600.0, true), (false, 3_600.0, false),
    ])
    func boostRetry(failed: Bool, seconds: TimeInterval, due: Bool) {
        let last = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(WordBoostRetry.isDue(failed: failed, lastTry: last, now: last.addingTimeInterval(seconds)) == due)
    }
}
