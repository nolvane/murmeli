import Foundation
import Testing
@testable import MurmeliKit

@Suite("Meeting speakers (#112, part 3)")
struct MeetingSpeakersTests {
    @Test("Speakers are numbered by who spoke first, whatever the model calls them")
    func numbering() {
        let turns = MeetingSpeakers.turns([(id: "S7", start: 5, end: 8), (id: "S2", start: 0, end: 4),
                                           (id: "S7", start: 12, end: 14)])
        #expect(turns.map(\.speaker) == [1, 2, 2])
        #expect(turns.first == .init(speaker: 1, start: 0, end: 4))
    }

    @Test("A speaker's segments join across a short pause, not across a long one or another speaker")
    func joining() {
        let turns = MeetingSpeakers.turns([(id: 0, start: 0, end: 3), (id: 0, start: 3.8, end: 6),
                                           (id: 0, start: 9, end: 10), (id: 1, start: 10.2, end: 12),
                                           (id: 0, start: 12.5, end: 13)])
        #expect(turns == [.init(speaker: 1, start: 0, end: 6), .init(speaker: 1, start: 9, end: 10),
                          .init(speaker: 2, start: 10.2, end: 12), .init(speaker: 1, start: 12.5, end: 13)])
    }

    @Test("A long turn is cut into pieces the speech model takes, nothing lost")
    func longTurn() {
        let turns = MeetingSpeakers.turns([(id: 0, start: 10, end: 85)])
        #expect(turns.count == 3)
        #expect(turns.allSatisfy { $0.duration <= 30 })
        #expect(turns.first?.start == 10)
        #expect(turns.last?.end == 85)
        #expect(zip(turns, turns.dropFirst()).allSatisfy { $0.end == $1.start })
    }

    @Test("Very short segments are dropped and don't count as a speaker")
    func short() {
        let turns = MeetingSpeakers.turns([(id: "a", start: 0, end: 0.1), (id: "b", start: 1, end: 3)])
        #expect(turns == [.init(speaker: 1, start: 1, end: 3)])
        #expect(MeetingSpeakers.turns([(id: "a", start: 0, end: 0.2)]).isEmpty)
    }

    @Test("A typed name is one line without Markdown signs, at most 40 characters; blank keeps the number")
    func names() {
        #expect(MeetingSpeakers.cleanName("  Anna  ") == "Anna")
        #expect(MeetingSpeakers.cleanName("**Bo**\nB.") == "Bo B.")
        #expect(MeetingSpeakers.cleanName("[x](y)") == "x(y)")
        #expect(MeetingSpeakers.cleanName("   ") == nil)
        #expect(MeetingSpeakers.cleanName("**") == nil)
        #expect(MeetingSpeakers.cleanName(String(repeating: "a", count: 60))?.count == 40)
    }

    @Test("The others' pieces are replaced by speaker; turns split by speaker and named")
    func transcript() {
        var transcript = MeetingTranscript(started: Date(timeIntervalSince1970: 0), appName: "Calls")
        transcript.add(.init(source: .me, start: 0, text: "Hello."))
        transcript.add(.init(source: .others, start: 2, text: "Hi, hi there."))
        transcript.replaceOthers(with: [.init(source: .others, start: 2, text: "Hi,", speaker: 1),
                                        .init(source: .others, start: 3, text: "hi there.", speaker: 2),
                                        .init(source: .others, start: 4, text: "Welcome.", speaker: 2)])
        #expect(transcript.speakers == [1, 2])
        let text = transcript.markdown(names: [.me: "Me", .others: "Others"], heading: "Meeting",
                                       speakerName: { $0 == 1 ? "Anna" : "Speaker \($0)" })
        #expect(text == """
        # Meeting

        **Me** (0:00): Hello.

        **Anna** (0:02): Hi,

        **Speaker 2** (0:03): hi there. Welcome.

        """)
        #expect(!text.contains("Others"))
    }

    @Test("Without speakers the transcript reads as before")
    func unchanged() {
        var transcript = MeetingTranscript(started: Date(timeIntervalSince1970: 0), appName: nil)
        transcript.add(.init(source: .others, start: 1, text: "One."))
        transcript.add(.init(source: .others, start: 5, text: "Two."))
        #expect(transcript.speakers.isEmpty)
        #expect(transcript.markdown(names: [.me: "Me", .others: "Others"], heading: "M")
                == "# M\n\n**Others** (0:01): One. Two.\n")
    }
}
