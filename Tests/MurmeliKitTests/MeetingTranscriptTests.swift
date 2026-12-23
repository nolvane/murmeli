import Foundation
import MurmeliKit
import Testing

@Suite("Meeting transcript (#112, D-82)")
struct MeetingTranscriptTests {
    private let names: [MeetingTranscript.Source: String] = [.me: "Me", .others: "Others"]

    @Test("Pieces of the two sources are kept in time order, whatever order they arrive in")
    func order() {
        var transcript = MeetingTranscript(started: Date(), appName: "Calls")
        transcript.add(.init(source: .others, start: 31, text: "Then Thursday."))
        transcript.add(.init(source: .me, start: 0, text: "Shall we start?"))
        transcript.add(.init(source: .others, start: 4, text: "Yes, go ahead."))
        #expect(transcript.pieces.map(\.start) == [0, 4, 31])
    }

    @Test("Consecutive pieces of one source make one turn; each turn shows its source and start time")
    func turns() {
        var transcript = MeetingTranscript(started: Date(), appName: nil)
        transcript.add(.init(source: .me, start: 0, text: "First part,"))
        transcript.add(.init(source: .me, start: 30, text: "second part."))
        transcript.add(.init(source: .others, start: 65, text: "Agreed."))
        transcript.add(.init(source: .me, start: 3_725, text: "Thanks."))
        #expect(transcript.markdown(names: names, heading: "Meeting") == """
            Meeting

            Me (0:00): First part, second part.

            Others (1:05): Agreed.

            Me (1:02:05): Thanks.

            """)
    }

    @Test("An empty or blank piece is dropped and text is trimmed")
    func blank() {
        var transcript = MeetingTranscript(started: Date(), appName: nil)
        transcript.add(.init(source: .me, start: 0, text: "  \n"))
        #expect(transcript.isEmpty)
        transcript.add(.init(source: .others, start: 1, text: "  Hello. \n"))
        #expect(transcript.pieces.map(\.text) == ["Hello."])
    }

    @Test("The clock reads minutes under an hour and hours above it, never negative")
    func clock() {
        #expect(MeetingTranscript.clock(0) == "0:00")
        #expect(MeetingTranscript.clock(59.9) == "0:59")
        #expect(MeetingTranscript.clock(600) == "10:00")
        #expect(MeetingTranscript.clock(7_200) == "2:00:00")
        #expect(MeetingTranscript.clock(-3) == "0:00")
    }

    @Test("A meeting stops at two hours; pieces are at most 30 s")
    func limits() {
        #expect(MeetingTranscript.maximumSeconds == 7_200)
        #expect(MeetingTranscript.pieceSeconds == 30)
    }

    @Test("A helper process of the app counts; another app's and WebKit's shared processes don't")
    func apps() {
        #expect(MeetingApps.belongs(processBundleID: "com.example.calls", to: "com.example.calls"))
        #expect(MeetingApps.belongs(processBundleID: "com.example.calls.helper.renderer", to: "com.example.calls"))
        #expect(!MeetingApps.belongs(processBundleID: "com.example.callsplus", to: "com.example.calls"))
        #expect(!MeetingApps.belongs(processBundleID: "com.example.other", to: "com.example.calls"))
        #expect(!MeetingApps.belongs(processBundleID: "com.apple.WebKit.GPU", to: "com.apple.Safari"))
        #expect(!MeetingApps.belongs(processBundleID: "com.apple.WebKit.GPU", to: "com.example.calls"))
        #expect(!MeetingApps.belongs(processBundleID: "com.example.calls", to: ""))
    }

    @Test("A meeting is recognized by its first turn in every language, with named speakers, an edited heading and hours")
    func recognized() {
        var english = MeetingTranscript(started: Date(), appName: nil)
        english.add(.init(source: .me, start: 0, text: "Hello."))
        english.add(.init(source: .others, start: 12, text: "Hi."))
        #expect(MeetingTranscript.isMeeting(text: english.markdown(names: [.me: "Me", .others: "Others"], heading: "Meeting, 9 December 2026 at 10:00")))
        for (me, others, heading) in [("Ich", "Andere", "Besprechung in FaceTime, 9. Dezember 2026 um 10:00"),
                                      ("Moi", "Autres", "Réunion, 9 décembre 2026 à 10:00"),
                                      ("Io", "Altri", "Riunione, 9 dicembre 2026 alle 10:00"),
                                      ("Yo", "Otros", "Reunión, 9 de diciembre de 2026, 10:00")] {
            let text = english.markdown(names: [.me: me, .others: others], heading: heading)
            #expect(MeetingTranscript.isMeeting(text: text), "\(heading)")
        }
        var named = MeetingTranscript(started: Date(), appName: "Calls")
        named.add(.init(source: .others, start: 3_725, text: "Budget.", speaker: 1))
        let text = named.markdown(names: [:], heading: "Meeting", speakerName: { _ in "Anna Keller" })
        #expect(text.contains("(1:02:05)"))
        #expect(MeetingTranscript.isMeeting(text: text))
        #expect(MeetingTranscript.isMeeting(text: "Budget review with Anna\n\n**Me** (0:00): Hello.\n"))
    }

    @Test("Voice notes, typed notes, a bold time further down and empty files are not meetings")
    func notRecognized() {
        #expect(!MeetingTranscript.isMeeting(text: "Garage anrufen\n\nWegen der Winterreifen.\n"))
        #expect(!MeetingTranscript.isMeeting(text: "# Ideen fürs Teamessen\n\nWir treffen uns am **Freitag** um 19 Uhr.\n"))
        #expect(!MeetingTranscript.isMeeting(text: "Plan\n\nFirst the agenda.\n\n**Standup** (9:30): every day\n"))
        #expect(!MeetingTranscript.isMeeting(text: "**Me** (0:00): only one line, no title"))
        #expect(!MeetingTranscript.isMeeting(text: "Agenda\n\n**Standup** at 9:30: every day\n"))
        #expect(!MeetingTranscript.isMeeting(text: ""))
        // #272: the same notes without bold signs are still no meetings.
        #expect(!MeetingTranscript.isMeeting(text: "Plan\n\nFirst the agenda.\n\nStandup (9:30): every day\n"))
        #expect(!MeetingTranscript.isMeeting(text: "Me (0:00): only one line, no title"))
        #expect(!MeetingTranscript.isMeeting(text: "Agenda\n\nStandup at 9:30: every day\n"))
        #expect(!MeetingTranscript.isMeeting(text: "Agenda\n\n(0:00): no name\n"))
        #expect(!MeetingTranscript.isMeeting(text: "Meeting\n\n"))
    }

    @Test("#272 (D-138): meetings recorded before, with bold names and a heading sign, are still meetings")
    func olderFormat() {
        #expect(MeetingTranscript.isMeeting(text: "# Besprechung in FaceTime, 10. Dezember 2026 um 09:00\n\n**Ich** (0:00): Hallo.\n"))
        #expect(MeetingTranscript.isMeeting(text: "Budget review with Anna\n\n**Me** (1:02:05): Hello.\n"))
    }

    @Test("D-155: a meeting recorded before is shown without its signs, everything else as it is")
    func withoutSigns() {
        let long = String(repeating: "Budget 2 * 3 ** 4. ", count: 400)
        #expect(MeetingTranscript.withoutSigns("# Besprechung, 3. Dezember\n\n**Ich** (0:00): Hallo **Anna**.\n\n**Anna** (1:02:05): \(long)\n")
            == "Besprechung, 3. Dezember\n\nIch (0:00): Hallo **Anna**.\n\nAnna (1:02:05): \(long)\n")
        // A turn whose first 200 characters end inside an emoji keeps it whole.
        let emoji = String(repeating: "👩‍👩‍👧", count: 250)
        #expect(MeetingTranscript.withoutSigns("T\n\n**Me** (0:00): \(emoji)") == "T\n\nMe (0:00): \(emoji)")
        // Not a meeting, or a newer one with a sign typed into its title: unchanged.
        for text in ["# Plan\n\n- **milk**\n", "# Plan\n\nFirst.\n\n**Standup** (9:30): every day\n",
                     "# My title\n\nMe (0:00): Hello.\n\n**Bo** (0:20): Thanks.\n", "Meeting\n\nMe (0:00): **Now**.\n", ""] {
            #expect(MeetingTranscript.withoutSigns(text) == text)
        }
        let shown = MeetingTranscript.withoutSigns("# A\n\n**Me** (0:00): Hello.\n")
        #expect(MeetingTranscript.isMeeting(text: shown) && MeetingTranscript.withoutSigns(shown) == shown)
    }

    @Test("#272 (D-138): a turn's name, also one with parentheses, and only in a turn")
    func turnName() {
        #expect(MeetingTranscript.isMeeting(text: "Meeting\n\nAnna (HR) (0:09): Hi.\n"))
        #expect(MeetingTranscript.turnNameLength(ofParagraph: "Anna (HR) (0:09): Hi.") == 9)
        #expect(MeetingTranscript.turnNameLength(ofParagraph: "Ich (1:02:05): Danke.") == 3)
        #expect(MeetingTranscript.turnNameLength(ofParagraph: "Speaker 2 (0:03): hi") == 9)
        #expect(MeetingTranscript.turnNameLength(ofParagraph: "Standup at 9:30: every day") == nil)
        #expect(MeetingTranscript.turnNameLength(ofParagraph: "(0:00): no name") == nil)
        // An older turn keeps its signs, which the editor's bold rule already styles.
        #expect(MeetingTranscript.turnNameLength(ofParagraph: "**Ich** (0:00): Hallo.") == nil)
        let long = "Me (0:00): " + String(repeating: "word ", count: 2_000)
        #expect(MeetingTranscript.turnNameLength(ofParagraph: long) == 2)
    }
}
