import Foundation
import Testing
@testable import MurmeliKit

/// Words from corrections (#77, D-41).
struct CorrectionDetectorTests {
    /// The field before the paste is `before` with the paste right after it; `after` is the field when the watch ends.
    private func detect(before: String = "Hallo Team. ", pasted: String, after: String, dictated: String? = nil)
        -> CorrectionPair? {
        let expected = before + pasted
        let start = before.utf16.count
        return CorrectionDetector.detect(expected: expected, actual: after,
                                         pasted: start..<(start + pasted.utf16.count),
                                         dictated: dictated ?? pasted)
    }

    @Test func findsAMisheardNameCorrectedByHand() {
        let pair = detect(pasted: "Ich frage Cloud nach dem Text.", after: "Hallo Team. Ich frage Kloud nach dem Text.")
        #expect(pair == CorrectionPair(wrong: "Cloud", right: "Kloud"))
    }

    @Test func findsAShortNameOfSeveralWords() {
        let pair = detect(pasted: "Schick es an mac book bitte.", after: "Hallo Team. Schick es an MacBook bitte.")
        #expect(pair == CorrectionPair(wrong: "mac book", right: "MacBook"))
    }

    @Test func typingOnAfterTheDictationStillFindsTheCorrection() {
        let pair = detect(pasted: "Ich frage Cloud dazu.", after: "Hallo Team. Ich frage Kloud dazu. Und dann gehe ich heim.")
        #expect(pair == CorrectionPair(wrong: "Cloud", right: "Kloud"))
    }

    @Test func anEditBeforeTheDictationDoesNotHideIt() {
        let pair = detect(pasted: "Ich frage Cloud dazu.", after: "Hallo liebes Team. Ich frage Kloud dazu.")
        #expect(pair == CorrectionPair(wrong: "Cloud", right: "Kloud"))
    }

    @Test func leavesEndingsPluralsAndCaseAlone() {
        #expect(detect(pasted: "Wir haben ein Haus gesehen.", after: "Hallo Team. Wir haben ein Häuser gesehen.") == nil)
        #expect(detect(pasted: "We had the meeting today.", after: "Hallo Team. We had the meetings today.") == nil)
        #expect(detect(pasted: "Ich frage cloud dazu.", after: "Hallo Team. Ich frage Cloud dazu.") == nil)
        #expect(detect(pasted: "Ich frage Cloud dazu.", after: "Hallo Team. Ich frage Cloud, dazu.") == nil)
    }

    @Test func leavesBiggerRewritesAlone() {
        // Several separate changes.
        #expect(detect(pasted: "Ich frage Cloud nach dem Tekst.", after: "Hallo Team. Ich frage Kloud nach dem Text.") == nil)
        // More than three words replaced.
        #expect(detect(pasted: "Das ist ein sehr langer Satz hier.",
                       after: "Hallo Team. Das ist komplett anders formuliert worden hier.") == nil)
        // A word that is not alike.
        #expect(detect(pasted: "Ich frage Peter dazu.", after: "Hallo Team. Ich frage Kloud dazu.") == nil)
    }

    @Test func leavesDeletionsInsertionsAndEditsOutsideAlone() {
        #expect(detect(pasted: "Ich frage Cloud dazu.", after: "Hallo Team. ") == nil)
        #expect(detect(pasted: "Ich frage Cloud dazu.", after: "Hallo Team. Ich frage dazu.") == nil)
        #expect(detect(pasted: "Ich frage Cloud dazu.", after: "Hallo Team. Ich frage Cloud gerne dazu.") == nil)
        #expect(detect(before: "Hallo Tim. ", pasted: "Ich frage dazu.", after: "Hallo Tom. Ich frage dazu.") == nil)
        #expect(detect(pasted: "Ich frage dazu.", after: "Hallo Team. Ich frage dazu.") == nil)
    }

    @Test func aOneWordDictationNeverCounts() {
        // A chat field emptied on send gets the next message typed in: no context to tell a correction.
        #expect(detect(before: "", pasted: "Cloud", after: "Kloud") == nil)
    }

    @Test func aWordOnlyTheRewritingChangedIsNoMishearing() {
        let pair = detect(pasted: "Ich frage Cloud dazu.", after: "Hallo Team. Ich frage Kloud dazu.",
                          dictated: "ich frag kloud dazu")
        #expect(pair == nil)
        // Case and accents don't matter for the transcript.
        let capital = detect(pasted: "Cloud macht das.", after: "Hallo Team. Kloud macht das.", dictated: "cloud macht das")
        #expect(capital == CorrectionPair(wrong: "Cloud", right: "Kloud"))
    }

    @Test func secretsNeverCount() {
        #expect(detect(pasted: "Der Code ist Abcd dazu.", after: "Hallo Team. Der Code ist A8x2k9Q7z1 dazu.") == nil)
    }
}

struct CorrectionLearningTests {
    private let pair = CorrectionPair(wrong: "Cloud", right: "Kloud")
    private let day: TimeInterval = 86_400
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let known: @Sendable (String) -> Bool = { ["cloud", "haus", "the", "rest"].contains($0.lowercased()) }

    private func record(_ learning: inout CorrectionLearning, _ pair: CorrectionPair, at date: Date,
                        dictionary: UserDictionary = .empty) -> DictionaryEntry? {
        learning.record(pair, now: date, dictionary: dictionary, isKnownWord: known)
    }

    @Test func theSecondTimeAddsAWord() {
        var learning = CorrectionLearning()
        #expect(record(&learning, pair, at: start) == nil)
        let entry = record(&learning, pair, at: start.addingTimeInterval(day))
        // The wrong side is an ordinary word: never a replacement (AC7).
        #expect(entry == .term("Kloud"))
        learning.markAdded(entry!, pair: pair)
        #expect(learning.isAdded(.term("kloud")))
        #expect(learning.unseen == 1)
        #expect(learning.pending.isEmpty)
        learning.markSeen()
        #expect(learning.unseen == 0)
    }

    @Test func farApartSpellingsOfAnUnknownWordBecomeAReplacement() {
        var learning = CorrectionLearning()
        let misheard = CorrectionPair(wrong: "Kwerwex", right: "Quorvex")
        _ = record(&learning, misheard, at: start)
        #expect(record(&learning, misheard, at: start)
                == .replacement(DictionaryReplacement(pattern: "Kwerwex", replacement: "Quorvex")))
        let alike = CorrectionPair(wrong: "Kubernetis", right: "Kubernetes")
        _ = record(&learning, alike, at: start)
        #expect(record(&learning, alike, at: start) == .term("Kubernetes"))
    }

    @Test func commonWordsAndKnownEntriesNeverCount() {
        var learning = CorrectionLearning()
        let toCommon = CorrectionPair(wrong: "Hause", right: "Haus")
        _ = record(&learning, toCommon, at: start)
        #expect(record(&learning, toCommon, at: start) == nil)
        let dictionary = UserDictionary(terms: ["kloud"])
        _ = record(&learning, pair, at: start, dictionary: dictionary)
        #expect(record(&learning, pair, at: start, dictionary: dictionary) == nil)
        let rules = UserDictionary(replacements: [DictionaryReplacement(pattern: "cloud", replacement: "Kloud AI")])
        _ = record(&learning, pair, at: start, dictionary: rules)
        #expect(record(&learning, pair, at: start, dictionary: rules) == nil)
    }

    @Test func aRemovedWordStaysOutForThirtyDays() {
        var learning = CorrectionLearning()
        _ = record(&learning, pair, at: start)
        learning.markAdded(record(&learning, pair, at: start)!, pair: pair)
        learning.removedByUser(.term("Kloud"), now: start)
        #expect(!learning.isAdded(.term("Kloud")))
        _ = record(&learning, pair, at: start.addingTimeInterval(day))
        #expect(record(&learning, pair, at: start.addingTimeInterval(2 * day)) == nil)
        let later = start.addingTimeInterval(31 * day)
        _ = record(&learning, pair, at: later)
        #expect(record(&learning, pair, at: later) == .term("Kloud"))
    }

    @Test func undoingARemovalGivesTheMarkBackAndLetsTheWordBeAddedAgain() {
        var learning = CorrectionLearning()
        let rule = DictionaryReplacement(pattern: "Kwerwex", replacement: "Quorvex")
        learning.markAdded(.term("Kloud"), pair: pair)
        learning.markAdded(.replacement(rule), pair: CorrectionPair(wrong: "Kwerwex", right: "Quorvex"))
        let before = learning
        learning.removedByUser(.term("Kloud"), now: start)
        learning.removedByUser(.replacement(rule), now: start)
        #expect(learning.removed.count == 2)
        learning.undoRemoval(of: .term("Kloud"))
        learning.undoRemoval(of: .replacement(rule))
        #expect(learning.added == before.added)
        #expect(learning.removed.isEmpty)
        learning.undoRemoval(of: .term("Kloud"))
        #expect(learning.added == before.added)
    }

    @Test func aCorrectionSeenOnceIsForgottenAfterThirtyDays() {
        var learning = CorrectionLearning()
        _ = record(&learning, pair, at: start)
        #expect(record(&learning, pair, at: start.addingTimeInterval(31 * day)) == nil)
        #expect(learning.pending.count == 1)
    }

    @Test func aFailedAddIsTriedAgainNextTime() {
        var learning = CorrectionLearning()
        _ = record(&learning, pair, at: start)
        #expect(record(&learning, pair, at: start) != nil)
        // Not marked added (the file could not be written): the next correction tries again.
        #expect(record(&learning, pair, at: start) != nil)
    }

    @Test func tellsWhetherAPairWasCounted() {
        var learning = CorrectionLearning()
        #expect(learning.count(pair, now: start, dictionary: .empty, isKnownWord: known) == .counted)
        #expect(learning.count(pair, now: start, dictionary: .empty, isKnownWord: known) == .add(.term("Kloud")))
        let toCommon = CorrectionPair(wrong: "Hause", right: "Haus")
        #expect(learning.count(toCommon, now: start, dictionary: .empty, isKnownWord: known) == .ignored)
        #expect(Set(CorrectionLearning.wordsToCheck(pair)) == ["kloud", "Cloud", "cloud"])
    }

    @Test func roundTripsAndIsCapped() throws {
        var learning = CorrectionLearning()
        for index in 0..<(CorrectionLearning.maxPending + 20) {
            _ = record(&learning, CorrectionPair(wrong: "Wort\(index)", right: "Word\(index)"), at: start)
        }
        #expect(learning.pending.count == CorrectionLearning.maxPending)
        let data = try JSONEncoder().encode(learning)
        #expect(try JSONDecoder().decode(CorrectionLearning.self, from: data) == learning)
    }

    @Test func anAddedEntryNoLongerInTheFileLosesItsMark() {
        var learning = CorrectionLearning()
        learning.markAdded(.term("Kloud"), pair: pair)
        learning.forgetMissing(in: UserDictionary(terms: ["Other"]))
        #expect(!learning.isAdded(.term("Kloud")))
    }
}
