import Foundation
import MurmeliKit
import Testing

/// #306 (D-162)
struct TranslationPackTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("A left page keeps the download, which ends when macOS has the pair")
    func leftPage() {
        var pack = TranslationPack()
        pack.answered(.available, at: start)
        pack.download(at: start)
        pack.requestFailed(pageLeft: true)
        #expect(pack.isDownloading(at: start + 5))
        // Back on the page: asked every second.
        pack.beginCheck()
        pack.answered(.available, at: start + 60)
        #expect(pack.isDownloading(at: start + 60))
        #expect(pack.nextCheck(at: start + 60) == 1)
        pack.answered(.unavailable, at: start + 60)
        #expect(pack.known == .available, "still loading")
        pack.answered(.installed, at: start + 61)
        #expect(pack.known == .installed)
        #expect(!pack.isDownloading(at: start + 61))
        #expect(pack.nextCheck(at: start + 61) == nil)
    }

    @Test("A declined question brings the button back at once, and a new click asks again")
    func declined() {
        var pack = TranslationPack()
        pack.answered(.available, at: start)
        pack.download(at: start)
        pack.requestFailed(pageLeft: false)
        #expect(pack.known == .available)
        #expect(!pack.isDownloading(at: start + 1))
        pack.download(at: start + 2)
        #expect(pack.isDownloading(at: start + 3))
    }

    @Test("A download that doesn't finish ends after ten minutes, also on a left page and with a clock set back")
    func timeLimit() {
        var pack = TranslationPack()
        pack.answered(.available, at: start)
        pack.download(at: start)
        pack.requestFailed(pageLeft: true)
        #expect(pack.isDownloading(at: start + 599))
        #expect(!pack.isDownloading(at: start + 600))
        #expect(!pack.isDownloading(at: start - 60))
        pack.beginCheck()
        pack.answered(.available, at: start + 601)
        #expect(pack.known == .available)
        #expect(!pack.isDownloading(at: start + 599), "it stays ended")
    }

    @Test("A downloaded pair stays downloaded for one and two other answers, and changes with the third",
          arguments: [TranslationPack.Answer.available, .unavailable])
    func wrongAnswers(other: TranslationPack.Answer) {
        var pack = TranslationPack()
        pack.answered(.installed, at: start)
        for second in [3.0, 6] {
            pack.answered(other, at: start + second)
            #expect(pack.known == .installed)
            #expect(pack.nextCheck(at: start + second) == 3)
        }
        pack.answered(other, at: start + 9)
        #expect(pack.known == other)
        #expect(pack.nextCheck(at: start + 9) == nil)
    }

    @Test("Only answers in a row count: an \"installed\" between them, or a new check, starts over")
    func inARow() {
        var pack = TranslationPack()
        pack.answered(.installed, at: start)
        for answer in [TranslationPack.Answer.available, .available, .installed, .available, .available] {
            pack.answered(answer, at: start)
        }
        #expect(pack.known == .installed)
        pack.beginCheck()
        pack.answered(.available, at: start)
        #expect(pack.known == .installed)
    }

    @Test("A missing pair shows with the first answer, is asked twice more, and corrects itself")
    func missing() {
        var pack = TranslationPack()
        #expect(pack.known == nil)
        pack.answered(.available, at: start)
        #expect(pack.known == .available)
        #expect(pack.nextCheck(at: start) == 3)
        var corrected = pack
        corrected.answered(.installed, at: start + 3)
        #expect(corrected.known == .installed)
        pack.answered(.available, at: start + 3)
        #expect(pack.nextCheck(at: start + 3) == 3)
        pack.answered(.available, at: start + 6)
        #expect(pack.nextCheck(at: start + 6) == nil)
    }
}
