import Foundation
import MurmeliKit
import Testing

/// #282 (D-144): both sides of a meeting stay on its clock when one of them delivers nothing for a while.
@Suite("A meeting's sides on one clock")
struct MeetingTimingTests {
    @Test("In step, or behind only by what is on its way: nothing moves")
    func inStep() {
        #expect(MeetingTiming.gap(clock: 60, cut: 45, waiting: 15 * 16_000, atCut: true) == nil)
        #expect(MeetingTiming.gap(clock: 60, cut: 45, waiting: Int(14.7 * 16_000), atCut: true) == nil)
        #expect(MeetingTiming.gap(clock: 60, cut: 60.2, waiting: 0, atCut: true) == nil, "ahead is no gap")
    }

    @Test("A source that starts 20 s late is moved on by these 20 s")
    func lateStart() throws {
        let gap = try #require(MeetingTiming.gap(clock: 20.5, cut: 0, waiting: 8_000, atCut: false))
        #expect(abs(gap - 20) < 0.001)
    }

    @Test("Behind by a little, a piece under way is not cut for it; at its next cut it is moved on")
    func small() throws {
        #expect(MeetingTiming.gap(clock: 61, cut: 45, waiting: 15 * 16_000, atCut: false) == nil)
        let gap = try #require(MeetingTiming.gap(clock: 61, cut: 45, waiting: 15 * 16_000, atCut: true))
        #expect(abs(gap - 1) < 0.001)
    }

    @Test("Silent for 10 s, the source is moved on while it is still away")
    func away() throws {
        let gap = try #require(MeetingTiming.gap(clock: 40, cut: 30, waiting: 0, atCut: false))
        #expect(abs(gap - 10) < 0.001)
    }
}
