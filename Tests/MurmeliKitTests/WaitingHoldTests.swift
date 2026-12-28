import Foundation
import MurmeliKit
import Testing

/// #283 (D-149)
struct WaitingHoldTests {
    @Test("Still held when the last dictation is done: recording starts, once")
    func startsWhenStillHeld() {
        var hold = WaitingHold()
        let answer1 = hold.take()
        #expect(!answer1, "nothing waits")
        hold.pressed()
        let answer2 = hold.take()
        #expect(answer2)
        let answer3 = hold.take()
        #expect(!answer3)
        let answer4 = hold.released()
        #expect(!answer4, "the release of the recording that started says nothing")
    }

    @Test("Released earlier: said once, and nothing starts")
    func releasedEarlier() {
        var hold = WaitingHold()
        hold.pressed()
        let answer5 = hold.released()
        #expect(answer5)
        let answer6 = hold.released()
        #expect(!answer6)
        let answer7 = hold.take()
        #expect(!answer7)
    }

    @Test("A lock or another shortcut forgets the press without a word")
    func forgotten() {
        var hold = WaitingHold()
        hold.pressed()
        hold.forget()
        let answer8 = hold.released()
        #expect(!answer8)
        let answer9 = hold.take()
        #expect(!answer9)
    }

    @Test("The translate key joining the waiting press makes it a translation, still when it is taken (D-160)")
    func translatesWaitingPress() {
        var hold = WaitingHold()
        hold.pressed()
        #expect(!hold.translates, "push to talk alone is a plain dictation")
        hold.translate()
        #expect(hold.isWaiting)
        #expect(hold.translates)
        let taken = hold.take()
        #expect(taken)
    }

    @Test("The next waiting press starts plain again (D-160)")
    func nextPressIsPlain() {
        var hold = WaitingHold()
        hold.pressed()
        hold.translate()
        _ = hold.take()
        hold.pressed()
        #expect(!hold.translates)
    }

    @Test("The translate key with no press waiting counts for nothing (D-160)")
    func translateKeyAlone() {
        var hold = WaitingHold()
        hold.translate()
        #expect(!hold.translates)
        #expect(!hold.isWaiting)
        let taken = hold.take()
        #expect(!taken)
    }

    @Test("The word boost is tried again only after a failure and a minute", arguments: [
        (true, 59.0, false), (true, 60.0, true), (true, 3_600.0, true), (true, -3_600.0, true), (false, 3_600.0, false),
    ])
    func boostRetry(failed: Bool, seconds: TimeInterval, due: Bool) {
        let last = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(WordBoostRetry.isDue(failed: failed, lastTry: last, now: last.addingTimeInterval(seconds)) == due)
    }
}
