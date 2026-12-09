import Testing
@testable import MurmeliKit

@Suite("Menu bar icon per state (#40)", .timeLimit(.minutes(1)))
struct StatusIconTests {

    @Test("While the model downloads: the waveform with a download badge")
    func downloading() {
        let look = StatusIcon.look(for: .downloading)
        #expect(look.symbol == "waveform")
        #expect(look.badge == .download)
        #expect(!look.tintRed)
    }

    @Test("While the model is prepared: the waveform with a preparing badge that differs from the download badge")
    func preparing() {
        let look = StatusIcon.look(for: .preparing)
        #expect(look.symbol == "waveform")
        #expect(look.badge == .preparing)
        #expect(StatusIcon.Badge.preparing.symbol != StatusIcon.Badge.download.symbol)
    }

    @Test("Ready: the plain waveform, as before")
    func ready() {
        #expect(StatusIcon.look(for: .ready) == StatusIcon.Look(symbol: "waveform", badge: nil, tintRed: false))
    }

    @Test("Failed: the warning triangle without a badge, as before")
    func failed() {
        #expect(StatusIcon.look(for: .failed) == StatusIcon.Look(symbol: "exclamationmark.triangle", badge: nil,
                                                                 tintRed: false))
    }

    @Test("Recording keeps the waveform and adds a red dot in the badge corner (owner's decision, 2026-12-09)")
    func recording() {
        #expect(StatusIcon.look(for: .recording) == StatusIcon.Look(symbol: "waveform", badge: .recording,
                                                                    tintRed: true))
        #expect(StatusIcon.Badge.recording.symbol == "circle.fill")
        // Only recording is red: the other badges stay template images the menu bar tints.
        for phase in [StatusIcon.Phase.downloading, .preparing, .ready, .transcribing, .failed] {
            #expect(!StatusIcon.look(for: phase).tintRed)
        }
    }

    @Test("Transcribing looks as before")
    func dictation() {
        #expect(StatusIcon.look(for: .transcribing) == StatusIcon.Look(symbol: "waveform.circle", badge: nil,
                                                                       tintRed: false))
    }

    @Test("The badges are filled SF Symbols: download arrow and three dots (owner's decision)")
    func badgeSymbols() {
        #expect(StatusIcon.Badge.download.symbol == "arrow.down.circle.fill")
        #expect(StatusIcon.Badge.preparing.symbol == "ellipsis.circle.fill")
    }
}
