import MurmeliKit
import SwiftUI

/// A text field's surface (#213, D-108, the design system's Text field): flat, 30 pt high, the ring whenever the cursor is
/// in it, also after a click.
private struct LookField: ViewModifier {
    let inRow: Bool
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(.look(.body))
            .foregroundStyle(.look(.textPrimary))
            .focused($focused)
            .padding(.horizontal, 10)
            .frame(height: DesignScale.controlHeight)
            .contentShape(Rectangle())
            // A click beside the text puts the cursor in, as in macOS's own field.
            .onTapGesture { focused = true }
            .modifier(ControlGround(fill: inRow ? .surfaceContent : .fillControl))
            .focusRing(focused, always: true, probe: "field")
            .opacity(isEnabled ? 1 : disabledOpacity)
    }
}

extension View {
    /// The shared look of a text field. `inRow` is for one that edits a table's row: on the page's ground, not on a fill.
    func lookField(inRow: Bool = false) -> some View { modifier(LookField(inRow: inRow)) }
}

extension View {
    /// What to type in an empty field, in the secondary text color: macOS draws a prompt lighter than text may be.
    func lookPrompt(_ prompt: Text, isEmpty: Bool) -> some View {
        overlay(alignment: .leading) {
            if isEmpty {
                prompt.font(.look(.body)).foregroundStyle(.look(.textSecondary)).lineLimit(1)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

/// A search field: the magnifier, the text and, once something is typed, a button that clears it.
struct LookSearchField: View {
    let prompt: LocalizedStringKey
    @Binding var text: String

    var body: some View {
        HStack(spacing: DesignScale.s) {
            Image(systemName: "magnifyingglass").foregroundStyle(.look(.textSecondary)).accessibilityHidden(true)
            TextField(prompt, text: $text, prompt: Text(verbatim: ""))
                .lookPrompt(Text(prompt), isEmpty: text.isEmpty)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.look(.textSecondary))
                }
                .buttonStyle(.plain)
                .focusable(false)
                .accessibilityLabel(Text("Clear"))
            }
        }
        .lookField()
    }
}

/// A shortcut as key caps, one per key (the design system's Shortcut field).
struct KeyCaps: View {
    let caps: [String]

    var body: some View {
        HStack(spacing: DesignScale.xs) {
            ForEach(Array(caps.enumerated()), id: \.offset) { _, cap in
                Text(verbatim: cap)
                    .font(.look(.caption))
                    .foregroundStyle(.look(.textPrimary))
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 22)
                    .frame(height: 20)
                    .background(RoundedRectangle(cornerRadius: DesignScale.innerRadius, style: .continuous).fill(.look(.surfaceSegment)))
            }
        }
    }
}
