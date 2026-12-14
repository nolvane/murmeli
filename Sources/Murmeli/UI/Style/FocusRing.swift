import AppKit
import MurmeliKit
import SwiftUI

/// Whether the keyboard or the pointer was used last, in any of Murmeli's windows (#213, D-108). Read from the app's
/// events and from `PagedWindow.sendEvent`, which `demo check` uses: a monitor never sees events sent to a window.
@MainActor
final class LastInput: ObservableObject {
    static let shared = LastInput()
    /// Focus rings show.
    @Published private(set) var isKeyboard = false
    private var monitor: Any?

    private init() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { event in
            MainActor.assumeIsolated { LastInput.shared.saw(event) }
            return event
        }
    }

    /// A window that was closed opens without a ring, whatever was pressed before it closed.
    func windowOpens() {
        if isKeyboard { isKeyboard = false }
    }

    func saw(_ event: NSEvent) {
        let now: Bool
        switch event.type {
        case .keyDown:
            now = KeyboardUse.afterKey(event.keyCode, command: event.modifierFlags.contains(.command), before: isKeyboard)
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            now = false
        default:
            return
        }
        if now != isKeyboard { isKeyboard = now }
    }
}

/// The ring around the control that has the keyboard: 2 pt in the accent color, 2 pt outside the control.
struct FocusRing: View {
    var radius: CGFloat = DesignScale.controlRadius
    /// Both are 2 pt.
    static let width: CGFloat = 2
    static let gap: CGFloat = 2

    var body: some View {
        let out = Self.width + Self.gap
        RingShape(radius: radius + out)
            .strokeBorder(.look(.accent), lineWidth: Self.width)
            .padding(-out)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A rounded rectangle whose corners never get larger than half its height: a switch's edge and an info button's or a
/// link's ring would otherwise have straight bits beside their corners.
private struct RingShape: InsettableShape {
    let radius: CGFloat
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let rect = rect.insetBy(dx: inset, dy: inset)
        let half = min(rect.width, rect.height) / 2
        let corner = max(0, radius - inset)
        // At half the height it is a capsule, whose corners are circles.
        return Path(roundedRect: rect, cornerRadius: min(corner, half), style: corner >= half * 0.8 ? .circular : .continuous)
    }

    func inset(by amount: CGFloat) -> RingShape { RingShape(radius: radius, inset: inset + amount) }
}

extension View {
    /// The ring while `focused`, only when the keyboard was used last. `always` is for text fields, which also show it
    /// after a click, since typing goes there.
    func focusRing(_ focused: Bool, always: Bool = false, radius: CGFloat = DesignScale.controlRadius,
                   probe: String? = nil) -> some View {
        modifier(FocusRingModifier(focused: focused, always: always, radius: radius, probe: probe))
    }
}

private struct FocusRingModifier: ViewModifier {
    let focused: Bool
    let always: Bool
    let radius: CGFloat
    let probe: String?
    @ObservedObject private var input = LastInput.shared

    func body(content: Content) -> some View {
        let shown = focused && (always || input.isKeyboard)
        content
            .overlay { if shown { FocusRing(radius: radius) } }
            // macOS's own ring would show after a click too.
            .focusEffectDisabled()
            .modifier(RingProbe(probe: probe, shown: shown))
    }
}

/// Tells `demo check` whether a kind of control shows its ring; nothing in normal use.
private struct RingProbe: ViewModifier {
    let probe: String?
    let shown: Bool

    func body(content: Content) -> some View {
        if UIProbe.isRecording, let probe {
            content.uiProbeValue("ring.\(probe)", value: shown ? "shown" : "none")
        } else {
            content
        }
    }
}

/// A control's flat ground: one fill, no border and no shadow; with Increase Contrast a thin line around it.
struct ControlGround: ViewModifier {
    var fill: DesignColor?
    var radius: CGFloat = DesignScale.controlRadius
    @Environment(\.increasedContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RingShape(radius: radius)
        content
            .background { if let fill { shape.fill(.look(fill)) } }
            .overlay {
                if contrast { shape.strokeBorder(.look(.textSecondary), lineWidth: 1).allowsHitTesting(false) }
            }
    }
}
