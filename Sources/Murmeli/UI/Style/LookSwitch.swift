import MurmeliKit
import SwiftUI

/// A switch alone, 38 by 22 pt (#213, D-108, the design system's Switch): a button underneath, so the keyboard works as
/// on macOS's, and a switch for VoiceOver.
struct LookSwitch<Label: View>: View {
    @Binding var isOn: Bool
    /// Read by VoiceOver; not drawn here.
    @ViewBuilder let label: Label
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button { isOn.toggle() } label: {
            LookSwitchFace(isOn: isOn)
        }
        .buttonStyle(SwitchButtonStyle())
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isOn)
        .accessibilityRepresentation { Toggle(isOn: $isOn) { label }.toggleStyle(.switch) }
    }

    private struct SwitchButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { Live(configuration: configuration) }

        private struct Live: View {
            let configuration: Configuration
            @Environment(\.isFocused) private var focused
            @Environment(\.isEnabled) private var isEnabled

            var body: some View {
                configuration.label
                    .focusRing(focused, radius: LookSwitchFace.size.height / 2, probe: "switch")
                    .opacity(isEnabled ? 1 : disabledOpacity)
                    .contentShape(Rectangle())
            }
        }
    }
}

/// A switch's picture: the accent fill when on, a neutral ground when off, a white knob.
struct LookSwitchFace: View {
    let isOn: Bool
    static let size = CGSize(width: 38, height: 22)
    static let knob: CGFloat = 18

    var body: some View {
        Circle()
            .fill(.white)
            .shadow(color: .black.opacity(0.2), radius: 1, y: 1)
            .frame(width: Self.knob, height: Self.knob)
            .padding((Self.size.height - Self.knob) / 2)
            .frame(width: Self.size.width, height: Self.size.height, alignment: isOn ? .trailing : .leading)
            .modifier(ControlGround(fill: isOn ? .accentFill : .fillSwitch, radius: Self.size.height / 2))
    }
}

/// A toggle outside the settings rows: its label, then the switch at the right end. A click on the label works it too.
struct LookSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: DesignScale.m) {
            configuration.label
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { configuration.isOn.toggle() }
            LookSwitch(isOn: configuration.$isOn) { configuration.label }
        }
    }
}
