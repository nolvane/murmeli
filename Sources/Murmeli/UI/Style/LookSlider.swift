import AppKit
import MurmeliKit
import SwiftUI

/// A slider in steps (#231, D-125, the design system's Slider): a thin flat track in the control fill, the part up to the
/// knob in the accent, a dot for each step and the switch's white knob, with an edge that keeps it visible on a white page.
/// Dragging or a click on the track takes the nearest step, the arrow keys move one step; for VoiceOver it is macOS's slider.
struct LookSlider: View {
    let label: LocalizedStringKey
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    /// The ring as with the keyboard, for the controls sheet of `render-previews`.
    var ringShown = false
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var isEnabled

    static let track: CGFloat = 4
    static let dot: CGFloat = 4

    init(_ label: LocalizedStringKey, value: Binding<Double>, in range: ClosedRange<Double>, step: Double, ringShown: Bool = false) {
        self.label = label
        _value = value
        self.range = range
        self.step = step
        self.ringShown = ringShown
    }

    private var stepping: SliderSteps { SliderSteps(range: range, step: step) }
    private var steps: Int { stepping.count }
    private var position: Int { stepping.index(of: value) }

    var body: some View {
        GeometryReader { proxy in
            let knob = LookKnob.size
            let usable = max(0, proxy.size.width - knob)
            let x = { (index: Int) in knob / 2 + usable * CGFloat(index) / CGFloat(steps) }
            let middle = proxy.size.height / 2
            ZStack(alignment: .topLeading) {
                Color.clear
                    .frame(width: proxy.size.width, height: Self.track)
                    .modifier(ControlGround(fill: .fillControl, radius: Self.track / 2))
                    .position(x: proxy.size.width / 2, y: middle)
                Capsule()
                    .fill(.look(SliderLook.fill))
                    .frame(width: x(position), height: Self.track)
                    .position(x: x(position) / 2, y: middle)
                ForEach(0...steps, id: \.self) { index in
                    Circle()
                        .fill(.look(index < position ? .onAccent : .fillSwitch))
                        .opacity(index < position ? 0.7 : 1)
                        .frame(width: Self.dot, height: Self.dot)
                        .position(x: x(index), y: middle)
                }
                LookKnob(edge: true)
                    .focusRing(focused || ringShown, always: ringShown, radius: knob / 2, probe: "slider")
                    .position(x: x(position), y: middle)
            }
            // A click on the track takes the nearest step, and so does every point of a drag; also the first click in a window
            // that isn't in front, as on macOS's slider.
            .overlay(TrackArea { x in
                // SwiftUI's `disabled` doesn't reach the AppKit view.
                if isEnabled { set(stepping.index(at: x, width: proxy.size.width, knob: knob)) }
            })
        }
        .frame(height: DesignScale.controlHeight)
        .opacity(isEnabled ? 1 : disabledOpacity)
        .focusable(interactions: .activate)
        .focused($focused)
        .focusEffectDisabled()
        .uiProbeValue("focused.slider", value: focused ? "yes" : "no")
        .onMoveCommand { direction in
            switch direction {
            case .left, .down: value = stepping.moved(value, by: -1)
            case .right, .up: value = stepping.moved(value, by: 1)
            default: break
            }
        }
        .accessibilityRepresentation {
            Slider(value: $value, in: range, step: step) { Text(label) }
        }
    }

    private func set(_ index: Int) {
        let new = stepping.value(at: index)
        if new != value { value = new }
    }
}

/// Where the slider takes the pointer: AppKit's, since a SwiftUI gesture would miss the first click in a window that isn't in
/// front. Tells the point's distance from the leading edge.
private struct TrackArea: NSViewRepresentable {
    let moved: (CGFloat) -> Void

    func makeNSView(context: Context) -> Area { Area() }
    func updateNSView(_ view: Area, context: Context) { view.moved = moved }

    final class Area: NSView {
        var moved: (CGFloat) -> Void = { _ in }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { moved(convert(event.locationInWindow, from: nil).x) }
        override func mouseDragged(with event: NSEvent) { moved(convert(event.locationInWindow, from: nil).x) }
    }
}

/// The white knob of a switch and a slider, with its soft shadow. `edge`: a line in the switch's off color around it, for a
/// knob that sits on the page rather than on a fill (3:1 against a white page).
struct LookKnob: View {
    var edge = false
    static let size: CGFloat = 18

    var body: some View {
        Circle()
            .fill(.white)
            .overlay { if edge { Circle().strokeBorder(.look(SliderLook.knobEdge), lineWidth: 1) } }
            .shadow(color: .black.opacity(0.2), radius: 1, y: 1)
            .frame(width: Self.size, height: Self.size)
    }
}
