import MurmeliKit
import Testing

@Suite("The slider's steps (#231)")
struct SliderStepsTests {
    let speed = SliderSteps(range: 0.35...0.65, step: 0.05)

    @Test("The read aloud speed has seven positions, today's speed in the middle")
    func positions() {
        #expect(speed.count == 6)
        #expect(speed.index(of: 0.5) == 3)
        #expect((0...6).map { speed.value(at: $0) } == [0.35, 0.4, 0.45, 0.5, 0.55, 0.6, 0.65])
        // A value between two steps belongs to the nearer one; one outside the range to its end.
        #expect(speed.index(of: 0.52) == 3)
        #expect(speed.index(of: 0.54) == 4)
        #expect(speed.index(of: 0.1) == 0)
        #expect(speed.index(of: 0.9) == 6)
    }

    @Test("An arrow key moves one step and stops at the ends (AC7)")
    func arrows() {
        #expect(speed.moved(0.5, by: 1) == 0.55)
        #expect(speed.moved(0.5, by: -1) == 0.45)
        #expect(speed.moved(0.65, by: 1) == 0.65)
        #expect(speed.moved(0.35, by: -1) == 0.35)
        // Seven presses from the middle end at the fastest, as written in the settings.
        var value = 0.5
        for _ in 0..<7 { value = speed.moved(value, by: 1) }
        #expect(value == 0.65)
    }

    @Test("A click or a drag takes the step nearest the pointer (AC7)")
    func pointer() {
        // A 260 pt track with an 18 pt knob: the knob's centre runs from 9 to 251 pt.
        #expect(speed.index(at: 9, width: 260, knob: 18) == 0)
        #expect(speed.index(at: 251, width: 260, knob: 18) == 6)
        #expect(speed.index(at: 130, width: 260, knob: 18) == 3)
        // Nearer the second of two steps.
        let first = 9 + 242.0 / 6, second = 9 + 2 * 242.0 / 6
        #expect(speed.index(at: first + 0.7 * (second - first), width: 260, knob: 18) == 2)
        // Beyond the ends, the ends.
        #expect(speed.index(at: -40, width: 260, knob: 18) == 0)
        #expect(speed.index(at: 400, width: 260, knob: 18) == 6)
    }
}
