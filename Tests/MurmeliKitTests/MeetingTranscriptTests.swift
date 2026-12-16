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
            # Meeting

            **Me** (0:00): First part, second part.

            **Others** (1:05): Agreed.

            **Me** (1:02:05): Thanks.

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
        #expect(!MeetingTranscript.isMeeting(text: "Meeting\n\n"))
    }
}
