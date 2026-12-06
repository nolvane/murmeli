import Testing
@testable import MurmeliKit

/// D-38: what happens once the app read the paste, the wait ran out, or something came first.
struct PasteWatchTests {
    @Test func readIntoATextFieldShowsTheCheckmarkAndRestores() {
        let result = PasteWatch.resolve(.read, textFieldSeen: true, hasSnapshot: true, clipboardStillOurs: true)
        #expect(result == .init(outcome: .pasted, restore: true, keepAsPlainText: false))
    }

    @Test func readWithRestoreOffKeepsTheDictation() {
        let result = PasteWatch.resolve(.read, textFieldSeen: true, hasSnapshot: false, clipboardStillOurs: true)
        #expect(result == .init(outcome: .pasted, restore: false, keepAsPlainText: false))
    }

    @Test func readWithoutATextFieldKeepsTheDictationAsToday() {
        let result = PasteWatch.resolve(.read, textFieldSeen: false, hasSnapshot: false, clipboardStillOurs: true)
        #expect(result == .init(outcome: .pastedWithoutTextField, restore: false, keepAsPlainText: false))
    }

    @Test func noReadInTimeSaysNotPastedAndKeepsTheDictation() {
        for snapshot in [true, false] {
            let result = PasteWatch.resolve(.timeout, textFieldSeen: true, hasSnapshot: snapshot, clipboardStillOurs: true)
            #expect(result == .init(outcome: .notPasted, restore: false, keepAsPlainText: true))
        }
    }

    @Test func somethingCopiedMeanwhileIsLeftAloneAndNothingIsSaid() {
        let result = PasteWatch.resolve(.timeout, textFieldSeen: true, hasSnapshot: true, clipboardStillOurs: false)
        #expect(result == .init(outcome: nil, restore: false, keepAsPlainText: false))
    }

    @Test func aLaterPasteOrQuittingPutsTheOriginalBackSilently() {
        let result = PasteWatch.resolve(.superseded, textFieldSeen: true, hasSnapshot: true, clipboardStillOurs: true)
        #expect(result == .init(outcome: nil, restore: true, keepAsPlainText: false))
    }

    @Test func aLaterPasteOrQuittingWithoutSnapshotKeepsTheDictation() {
        let result = PasteWatch.resolve(.superseded, textFieldSeen: true, hasSnapshot: false, clipboardStillOurs: true)
        #expect(result == .init(outcome: nil, restore: false, keepAsPlainText: true))
        let changed = PasteWatch.resolve(.superseded, textFieldSeen: true, hasSnapshot: false, clipboardStillOurs: false)
        #expect(changed == .init(outcome: nil, restore: false, keepAsPlainText: false))
    }

    @Test func theOutcomeShowsOnlyForTheLatestPaste() {
        #expect(PasteWatch.showsOutcome(paste: 3, latest: 3))
        #expect(!PasteWatch.showsOutcome(paste: 3, latest: 4))
    }

    @Test func waitsThreeSecondsAndAShortGraceAfterTheRead() {
        #expect(PasteWatch.timeout == 3)
        #expect(PasteWatch.graceAfterRead > 0 && PasteWatch.graceAfterRead < 0.5)
    }
}
