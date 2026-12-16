import Foundation

/// The steps of the design system's slider (#231, D-125): which step a value is on, the value of a step (on the step itself,
/// so 0.35 + 3 × 0.05 reads back as 0.5), a move by the arrow keys that stops at the ends, and the step nearest a point on
/// the track.
public struct SliderSteps: Equatable, Sendable {
    public let range: ClosedRange<Double>
    public let step: Double

    public init(range: ClosedRange<Double>, step: Double) {
        self.range = range
        self.step = step
    }

    /// Steps from one end to the other: seven positions are six steps.
    public var count: Int { max(1, Int(((range.upperBound - range.lowerBound) / step).rounded())) }

    public func index(of value: Double) -> Int {
        min(count, max(0, Int(((value - range.lowerBound) / step).rounded())))
    }

    public func value(at index: Int) -> Double {
        let index = min(count, max(0, index))
        return ((range.lowerBound + Double(index) * step) * 1_000_000).rounded() / 1_000_000
    }

    /// An arrow key: one step, never past an end.
    public func moved(_ value: Double, by offset: Int) -> Double {
        self.value(at: index(of: value) + offset)
    }

    /// The step nearest a point `x` from the track's leading edge, on a track `width` wide whose knob is `knob` wide: the
    /// knob's centre runs from half a knob in to half a knob before the end.
    public func index(at x: Double, width: Double, knob: Double) -> Int {
        let usable = max(1, width - knob)
        return min(count, max(0, Int(((x - knob / 2) / usable * Double(count)).rounded())))
    }
}
