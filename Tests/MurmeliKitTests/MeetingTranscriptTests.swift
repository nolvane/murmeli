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

    @Test("A helper process of the app counts, another app's doesn't; Safari's pages play through WebKit")
    func apps() {
        #expect(MeetingApps.belongs(processBundleID: "com.example.calls", to: "com.example.calls"))
        #expect(MeetingApps.belongs(processBundleID: "com.example.calls.helper.renderer", to: "com.example.calls"))
        #expect(!MeetingApps.belongs(processBundleID: "com.example.callsplus", to: "com.example.calls"))
        #expect(!MeetingApps.belongs(processBundleID: "com.example.other", to: "com.example.calls"))
        #expect(MeetingApps.belongs(processBundleID: "com.apple.WebKit.GPU", to: "com.apple.Safari"))
        #expect(!MeetingApps.belongs(processBundleID: "com.apple.WebKit.GPU", to: "com.example.calls"))
        #expect(!MeetingApps.belongs(processBundleID: "com.example.calls", to: ""))
    }
}
