import Testing
@testable import MurmeliKit

/// D-38: the dictation fitted to the text after the cursor. Conservative: what it must leave alone matters most.
struct SentenceFitTests {
    // MARK: Final punctuation

    @Test func dropsTheFinalPeriodBeforeLowercaseText() {
        #expect(SentenceFit.fittingEnd("ein schöner Tag.", after: .known("und")) == "ein schöner Tag")
        #expect(SentenceFit.fittingEnd("a nice day.", after: .known(" an")) == "a nice day")
    }

    @Test func keepsQuestionAndExclamationMarks() {
        #expect(SentenceFit.fittingEnd("really?", after: .known("and")) == "really?")
        #expect(SentenceFit.fittingEnd("wow!", after: .known("and")) == "wow!")
        #expect(SentenceFit.fittingEnd("well…", after: .known("and")) == "well…")
    }

    @Test func dropsOwnPunctuationBeforePunctuation() {
        #expect(SentenceFit.fittingEnd("a nice day.", after: .known(". S")) == "a nice day")
        #expect(SentenceFit.fittingEnd("first,", after: .known(", s")) == "first")
        #expect(SentenceFit.fittingEnd("note:", after: .known("; a")) == "note")
        #expect(SentenceFit.fittingEnd("done;", after: .known("!")) == "done")
        #expect(SentenceFit.fittingEnd("really?", after: .known("?")) == "really?")
    }

    @Test func keepsTheEndBeforeACapitalALineBreakOrTheEndOfTheField() {
        #expect(SentenceFit.fittingEnd("a nice day.", after: .known("The")) == "a nice day.")
        #expect(SentenceFit.fittingEnd("a nice day.", after: .known(" The")) == "a nice day.")
        #expect(SentenceFit.fittingEnd("a nice day.", after: .known("\nand")) == "a nice day.")
        #expect(SentenceFit.fittingEnd("a nice day.", after: .known("")) == "a nice day.")
        #expect(SentenceFit.fittingEnd("a nice day.", after: .known("  ")) == "a nice day.")
        #expect(SentenceFit.fittingEnd("a nice day.", after: .known("3 a")) == "a nice day.")
    }

    @Test func keepsThePeriodOfAbbreviationsAndNumbers() {
        #expect(SentenceFit.fittingEnd("Farben, z.B.", after: .known("rot")) == "Farben, z.B.")
        #expect(SentenceFit.fittingEnd("colours, e.g.", after: .known("red")) == "colours, e.g.")
        #expect(SentenceFit.fittingEnd("am 3.", after: .known("mai")) == "am 3.")
        #expect(SentenceFit.fittingEnd("Termin bei Dr.", after: .known("müller")) == "Termin bei Dr.")
        #expect(SentenceFit.fittingEnd("Äpfel, Birnen usw.", after: .known("sind")) == "Äpfel, Birnen usw.")
        #expect(SentenceFit.fittingEnd("apples, pears etc.", after: .known(", and")) == "apples, pears etc.")
        #expect(SentenceFit.fittingEnd("wait...", after: .known("and")) == "wait...")
    }

    @Test func leavesEverythingAloneWhenTheAppDoesNotTell() {
        #expect(SentenceFit.fittingEnd("a nice day.", after: .unknown) == "a nice day.")
    }

    @Test func neverLowersACapital() {
        #expect(SentenceFit.fittingEnd("Haus.", after: .known("und")) == "Haus")
        #expect(SentenceFit.fittingEnd("Zürich", after: .known("ist")) == "Zürich")
    }

    // MARK: Space after the dictation

    @Test func addsASpaceBeforeAFollowingWord() {
        #expect(SmartSpacing.needsTrailingSpace(text: "nice", after: .known("day")))
        #expect(SmartSpacing.needsTrailingSpace(text: "nice", after: .known("(x)")))
        #expect(SmartSpacing.needsTrailingSpace(text: "nice", after: .known("42")))
    }

    @Test func addsNoSecondSpaceAndNoneBeforePunctuation() {
        #expect(!SmartSpacing.needsTrailingSpace(text: "nice", after: .known(" day")))
        #expect(!SmartSpacing.needsTrailingSpace(text: "nice ", after: .known("day")))
        #expect(!SmartSpacing.needsTrailingSpace(text: "nice", after: .known(", and")))
        #expect(!SmartSpacing.needsTrailingSpace(text: "nice", after: .known(".")))
        #expect(!SmartSpacing.needsTrailingSpace(text: "nice", after: .known(")")))
        #expect(!SmartSpacing.needsTrailingSpace(text: "nice", after: .known("\nday")))
        #expect(!SmartSpacing.needsTrailingSpace(text: "(", after: .known("day")))
    }

    @Test func addsNoSpaceAtTheEndOfTheFieldOrWhenUnknown() {
        #expect(!SmartSpacing.needsTrailingSpace(text: "nice", after: .known("")))
        #expect(!SmartSpacing.needsTrailingSpace(text: "nice", after: .unknown))
        #expect(!SmartSpacing.needsTrailingSpace(text: "", after: .known("day")))
    }

    // MARK: Together, as the paste applies them

    @Test func insertingBetweenTwoWordsGivesOneSpaceOnEachSide() {
        #expect(SentenceFit.fit("nice.", before: .known("a"), after: .known(" day")) == " nice")
        #expect(SentenceFit.fit("nice.", before: .known("a "), after: .known("day")) == "nice ")
        #expect(SentenceFit.fit("nice", before: .known("a "), after: .known(" day")) == "nice")
    }

    @Test func aSelectionIsFittedToTheTextAfterIt() {
        // "a [big] day" with "big" selected: before is "a ", after is " da".
        #expect(SentenceFit.fit("nice.", before: .known("a "), after: .known(" da")) == "nice")
    }

    @Test func unknownSurroundingsChangeNothing() {
        #expect(SentenceFit.fit("Nice day.", before: .unknown, after: .unknown) == "Nice day.")
    }
}
