import Testing
@testable import MurmeliKit

@Suite("Overlay blend between phases (#56)")
struct OverlayBlendTests {

    @Test("The wave starts at the old phase's bars and ends at the new phase's")
    func endpoints() {
        #expect(OverlayBlend.mix(from: 0.8, to: 0.2, elapsed: 0) == 0.8)
        #expect(OverlayBlend.mix(from: 0.8, to: 0.2, elapsed: OverlayBlend.duration) == 0.2)
        #expect(OverlayBlend.mix(from: 0.8, to: 0.2, elapsed: 5) == 0.2)
        #expect(OverlayBlend.mix(from: 0.8, to: 0.2, elapsed: -1) == 0.8)
    }

    @Test("It never switches in a single frame: at 60 frames a second each frame moves a small part of the way")
    func neverJumps() {
        var previous = OverlayBlend.mix(from: 1, to: 0, elapsed: 0)
        var frame = 1.0 / 60
        while frame <= OverlayBlend.duration + 1.0 / 60 {
            let value = OverlayBlend.mix(from: 1, to: 0, elapsed: frame)
            #expect(previous - value >= 0, "moves one way only")
            #expect(previous - value <= 0.15, "at most 15 % of the way in one frame")
            previous = value
            frame += 1.0 / 60
        }
        #expect(previous == 0)
    }

    @Test("Halfway it is halfway, and the blend lasts long enough to be seen")
    func halfway() {
        #expect(abs(OverlayBlend.mix(from: 0, to: 1, elapsed: OverlayBlend.duration / 2) - 0.5) < 0.0001)
        #expect(OverlayBlend.duration >= 0.2 && OverlayBlend.duration <= 0.4)
    }
}
