import MurmeliKit
import SwiftUI

/// Two to four views of the same page (#213, D-108, the design system's Segments). One stop for Tab, the arrow keys move
/// the choice; for VoiceOver it is macOS's segmented control.
struct LookSegments<Value: Hashable>: View {
    let label: LocalizedStringKey
    @Binding var selection: Value
    let choices: [(title: LocalizedStringKey, value: Value)]
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var isEnabled

    init(_ label: LocalizedStringKey, selection: Binding<Value>, choices: [(title: LocalizedStringKey, value: Value)]) {
        self.label = label
        _selection = selection
        self.choices = choices
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(choices.enumerated()), id: \.element.value) { _, choice in
                Button { selection = choice.value } label: { Text(choice.title) }
                    .buttonStyle(SegmentStyle(chosen: choice.value == selection, focused: focused))
                    .focusable(false)
            }
        }
        .padding(2)
        .frame(height: DesignScale.controlHeight)
        .modifier(ControlGround(fill: .fillControl))
        .opacity(isEnabled ? 1 : disabledOpacity)
        .focusable(interactions: .activate)
        .focused($focused)
        .focusEffectDisabled()
        .uiProbeValue("focused.segments", value: focused ? "yes" : "no")
        .onMoveCommand { direction in
            switch direction {
            case .left: step(-1)
            case .right: step(1)
            default: break
            }
        }
        .accessibilityRepresentation {
            Picker(label, selection: $selection) {
                ForEach(Array(choices.enumerated()), id: \.element.value) { _, choice in Text(choice.title).tag(choice.value) }
            }
            .pickerStyle(.segmented)
        }
    }

    private func step(_ offset: Int) {
        guard let index = choices.firstIndex(where: { $0.value == selection }), choices.indices.contains(index + offset) else { return }
        selection = choices[index + offset].value
    }
}

/// One segment; the ring sits on the chosen one while the control has the keyboard.
struct SegmentStyle: ButtonStyle {
    let chosen: Bool
    var focused = false

    func makeBody(configuration: Configuration) -> some View {
        Live(chosen: chosen, focused: focused, label: configuration.label)
    }

    private struct Live: View {
        let chosen: Bool
        let focused: Bool
        let label: Configuration.Label
        @State private var hovered = false

        var body: some View {
            label
                .font(.look(.rowLabel))
                .lineLimit(1)
                .foregroundStyle(.look(chosen || hovered ? .textPrimary : .textSecondary))
                .padding(.horizontal, DesignScale.m)
                .frame(maxHeight: .infinity)
                .background {
                    if chosen {
                        RoundedRectangle(cornerRadius: DesignScale.innerRadius, style: .continuous).fill(.look(.surfaceSegment))
                    }
                }
                .focusRing(chosen && focused, radius: DesignScale.innerRadius)
                .contentShape(Rectangle())
                .onHover { hovered = $0 }
        }
    }
}
