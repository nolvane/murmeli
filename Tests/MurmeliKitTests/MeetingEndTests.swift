import Foundation
import MurmeliKit
import Testing

@Suite("When a meeting ends by itself (#264, D-135)")
struct MeetingEndTests {
    let start = Date(timeIntervalSinceReferenceDate: 0)

    /// Runs reads every half second from `from` to `to` seconds and returns the actions with their times. The app's
    /// sound output follows its microphone unless given.
    @discardableResult
    func run(_ end: inout MeetingEnd, from: Double, to: Double, input: Bool?, output: Bool? = nil, others: Bool,
             me: Bool = false, paused: Bool = false, audible: Bool = true) -> [(Double, MeetingEnd.Action)] {
        var actions: [(Double, MeetingEnd.Action)] = []
        var t = from
        while t <= to {
            let read = MeetingEnd.Read(appInput: input, appOutput: output ?? input, othersSound: others, meSpeech: me,
                                       paused: paused, othersAudible: audible)
            if let action = end.update(read, at: start.addingTimeInterval(t)) { actions.append((t, action)) }
            t += 0.5
        }
        return actions
    }

    @Test("A call that ends, the app letting go of microphone and sound, stops the meeting after the grace time (AC1)")
    func callEnds() {
        var end = MeetingEnd(recordsApp: true, at: start)
        #expect(run(&end, from: 0, to: 60, input: true, others: true).isEmpty)
        let actions = run(&end, from: 60.5, to: 100, input: false, others: false)
        #expect(actions.count == 1)
        #expect(actions.first?.1 == .stop(.callEnded))
        let at = actions.first?.0 ?? 0
        #expect(at >= 60.5 + MeetingEnd.grace && at <= 60.5 + MeetingEnd.grace + 1)
    }

    @Test("A short drop of microphone and sound, as at a device change, does not stop it (AC3)")
    func shortDrop() {
        var end = MeetingEnd(recordsApp: true, at: start)
        run(&end, from: 0, to: 30, input: true, others: true)
        #expect(run(&end, from: 30.5, to: 38, input: false, others: false).isEmpty)
        #expect(run(&end, from: 38.5, to: 200, input: true, others: true).isEmpty)
    }

    @Test("A failed read is not taken for a call that ended")
    func unknownRead() {
        var end = MeetingEnd(recordsApp: true, at: start)
        run(&end, from: 0, to: 30, input: true, others: true)
        #expect(run(&end, from: 30.5, to: 200, input: nil, others: true).isEmpty)
    }

    @Test("An app meeting that never had the microphone never stops or asks (AC4)")
    func neverArmed() {
        var end = MeetingEnd(recordsApp: true, at: start)
        #expect(run(&end, from: 0, to: 1_000, input: false, others: false).isEmpty)
        var unknown = MeetingEnd(recordsApp: true, at: start)
        #expect(run(&unknown, from: 0, to: 1_000, input: nil, others: false).isEmpty)
    }

    @Test("The microphone let go while the others are heard: it asks instead of stopping (AC5)")
    func mutedAsks() {
        var end = MeetingEnd(recordsApp: true, at: start)
        run(&end, from: 0, to: 30, input: true, others: true)
        let actions = run(&end, from: 30.5, to: 60, input: false, output: true, others: true)
        #expect(actions.map(\.1) == [.ask(.muted)])
    }

    @Test("Muted in a quiet call, the app's sound still open: it asks, never stops by itself")
    func mutedQuietAsks() {
        var end = MeetingEnd(recordsApp: true, at: start)
        run(&end, from: 0, to: 30, input: true, others: true)
        let actions = run(&end, from: 30.5, to: 60, input: false, output: true, others: false)
        #expect(actions.map(\.1) == [.ask(.muted)])
    }

    @Test("Asked and the microphone comes back: the question goes away")
    func askWithdrawn() {
        var end = MeetingEnd(recordsApp: true, at: start)
        run(&end, from: 0, to: 30, input: true, others: true)
        run(&end, from: 30.5, to: 60, input: false, output: true, others: true)
        #expect(run(&end, from: 60.5, to: 61, input: true, others: true).map(\.1) == [.withdraw])
        #expect(end.asking == nil)
    }

    @Test("Keep recording holds the question until the microphone comes back, whatever the others do (AC5)")
    func keepHolds() {
        var end = MeetingEnd(recordsApp: true, at: start)
        run(&end, from: 0, to: 30, input: true, others: true)
        run(&end, from: 30.5, to: 50, input: false, output: true, others: true)
        end.keep()
        #expect(end.asking == nil)
        #expect(run(&end, from: 50.5, to: 200, input: false, output: true, others: true).isEmpty)
        #expect(run(&end, from: 200.5, to: 250, input: false, output: true, others: false).isEmpty)
        // Back in the call and muted again: asked again.
        run(&end, from: 250.5, to: 260, input: true, others: true)
        #expect(run(&end, from: 260.5, to: 290, input: false, output: true, others: true).map(\.1) == [.ask(.muted)])
    }

    @Test("Kept, then the app leaves the call: it stops")
    func keepThenLeave() {
        var end = MeetingEnd(recordsApp: true, at: start)
        run(&end, from: 0, to: 30, input: true, others: true)
        run(&end, from: 30.5, to: 50, input: false, output: true, others: true)
        end.keep()
        #expect(run(&end, from: 50.5, to: 80, input: false, output: false, others: false).map(\.1) == [.stop(.callEnded)])
    }

    @Test("A question nobody answers stops the meeting after two minutes")
    func unanswered() {
        var end = MeetingEnd(recordsApp: true, at: start)
        run(&end, from: 0, to: 30, input: true, others: true)
        let actions = run(&end, from: 30.5, to: 300, input: false, output: true, others: false)
        #expect(actions.map(\.1) == [.ask(.muted), .stop(.unanswered)])
        if actions.count == 2 {
            #expect(abs(actions[1].0 - actions[0].0 - MeetingEnd.answerTime) <= 0.5)
        }
    }

    @Test("Asked, then the app leaves the call: it stops at once, without waiting for an answer")
    func askedThenLeave() {
        var end = MeetingEnd(recordsApp: true, at: start)
        run(&end, from: 0, to: 30, input: true, others: true)
        run(&end, from: 30.5, to: 50, input: false, output: true, others: true)
        #expect(run(&end, from: 50.5, to: 70, input: false, output: false, others: false).map(\.1) == [.stop(.callEnded)])
    }

    @Test("The app keeps the microphone but nobody says anything for minutes: it asks (AC6)")
    func longSilence() {
        var end = MeetingEnd(recordsApp: true, at: start)
        run(&end, from: 0, to: 10, input: true, others: true, me: true)
        let actions = run(&end, from: 10.5, to: 10 + MeetingEnd.silence + 5, input: true, others: false)
        #expect(actions.map(\.1) == [.ask(.silence)])
        // Sound returns: the question goes away.
        #expect(run(&end, from: 400, to: 400, input: true, others: true).map(\.1) == [.withdraw])
    }

    @Test("Speech from me alone keeps a meeting from asking")
    func meSpeaking() {
        var end = MeetingEnd(recordsApp: true, at: start)
        run(&end, from: 0, to: 10, input: true, others: true)
        var t = 10.5
        while t < 1_000 {
            let me = t.truncatingRemainder(dividingBy: 60) < 1
            #expect(end.update(.init(appInput: true, appOutput: true, othersSound: false, meSpeech: me, paused: false),
                               at: start.addingTimeInterval(t)) == nil)
            t += 0.5
        }
    }

    @Test("Keep recording after a quiet question holds it until sound returns, then counts anew")
    func keepSilence() {
        var end = MeetingEnd(recordsApp: false, at: start)
        run(&end, from: 0, to: MeetingEnd.silence + 1, input: nil, others: false)
        end.keep()
        #expect(run(&end, from: MeetingEnd.silence + 1.5, to: 1_000, input: nil, others: false).isEmpty)
        run(&end, from: 1_000.5, to: 1_000.5, input: nil, others: false, me: true)
        let again = run(&end, from: 1_001, to: 1_001 + MeetingEnd.silence + 1, input: nil, others: false)
        #expect(again.map(\.1) == [.ask(.silence)])
    }

    @Test("A paused meeting whose call ends stops too (AC8)")
    func pausedCallEnds() {
        var end = MeetingEnd(recordsApp: true, at: start)
        run(&end, from: 0, to: 30, input: true, others: true)
        run(&end, from: 30.5, to: 40, input: true, others: false, paused: true)
        let actions = run(&end, from: 40.5, to: 80, input: false, others: false, paused: true)
        #expect(actions.map(\.1) == [.stop(.callEnded)])
    }

    @Test("Paused and muted, the app's sound open: nothing while paused, asked after Resume")
    func pausedMuted() {
        var end = MeetingEnd(recordsApp: true, at: start)
        run(&end, from: 0, to: 30, input: true, others: true)
        #expect(run(&end, from: 30.5, to: 600, input: false, output: true, others: false, paused: true).isEmpty)
        #expect(run(&end, from: 600.5, to: 602, input: false, output: true, others: false).map(\.1) == [.ask(.muted)])
    }

    @Test("Asked while the others are heard: a muted listener in a running call is never stopped for not answering")
    func mutedListener() {
        var end = MeetingEnd(recordsApp: true, at: start)
        run(&end, from: 0, to: 30, input: true, others: true)
        let actions = run(&end, from: 30.5, to: 1_000, input: false, output: true, others: true)
        #expect(actions.map(\.1) == [.ask(.muted)])
    }

    @Test("An app whose sound was never heard (no permission): an unanswered question never stops it")
    func neverAudible() {
        var end = MeetingEnd(recordsApp: true, at: start)
        run(&end, from: 0, to: 30, input: true, others: false, audible: false)
        let actions = run(&end, from: 30.5, to: 1_000, input: false, output: true, others: false, audible: false)
        #expect(actions.map(\.1) == [.ask(.muted)])
    }

    @Test("A read of microphone and sound closed, then failed reads: the countdown starts again, no stop")
    func failedReadsAfterDrop() {
        var end = MeetingEnd(recordsApp: true, at: start)
        run(&end, from: 0, to: 30, input: true, others: true)
        run(&end, from: 30.5, to: 30.5, input: false, others: false)
        #expect(run(&end, from: 31, to: 60, input: nil, others: false).isEmpty)
        #expect(run(&end, from: 60.5, to: 120, input: true, others: true).isEmpty)
    }

    @Test("A paused meeting never asks for silence, and the pause doesn't count as silence after Resume")
    func pausedSilence() {
        var end = MeetingEnd(recordsApp: false, at: start)
        #expect(run(&end, from: 0, to: 1_000, input: nil, others: false, paused: true).isEmpty)
        #expect(run(&end, from: 1_000.5, to: 1_000 + MeetingEnd.silence - 5, input: nil, others: false).isEmpty)
    }

    @Test("A microphone-only meeting asks after five minutes without speech (Decision B)")
    func microphoneOnly() {
        var end = MeetingEnd(recordsApp: false, at: start)
        run(&end, from: 0, to: 20, input: nil, others: false, me: true)
        let actions = run(&end, from: 20.5, to: 20 + MeetingEnd.silence + 5, input: nil, others: false)
        #expect(actions.map(\.1) == [.ask(.silence)])
        // It never stops for a call it cannot see.
        var other = MeetingEnd(recordsApp: false, at: start)
        #expect(!run(&other, from: 0, to: 2_000, input: false, others: false, me: true)
            .contains { if case .stop(.callEnded) = $0.1 { true } else { false } })
    }

    @Test("The rules' numbers: the grace time is longer than the call watch's device change allowance")
    func numbers() {
        #expect(MeetingEnd.grace > Double(CallDetector.quietReads) * 2 + 2)
        #expect(MeetingEnd.silence == 300)
        #expect(MeetingEnd.answerTime == 120)
    }
}
