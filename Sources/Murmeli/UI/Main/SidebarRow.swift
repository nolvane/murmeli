import MurmeliKit
import SwiftUI

/// A row of the sidebar (#214, D-109, the design system's Sidebar item): light violet when chosen, stronger while the arrow
/// keys choose it, no border; with Increase Contrast a thin edge.
struct SidebarRow<Label: View>: View {
    var chosen = false
    /// The rows have the keyboard, and it was used last.
    var keyboard = false
    /// A stop of its own for Tab; false for rows the arrow keys move through.
    var isTabStop = true
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var hovered = false
    @Environment(\.increasedContrast) private var contrast

    var body: some View {
        if isTabStop {
            button.buttonStyle(.look(.plain))
        } else {
            // `.look(.plain)` would draw its ring on every row while the rows' container has the keyboard.
            button.buttonStyle(.plain).focusable(false)
        }
    }

    private var button: some View {
        Button(action: action) {
            label
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: DesignScale.sidebarRow, alignment: .leading)
                .contentShape(Rectangle())
                .background {
                    if let ground = RowGround.color(selected: chosen, hovered: hovered, keyboard: keyboard, hover: .fillControl) {
                        shape.fill(.look(ground))
                    }
                }
                .overlay {
                    if chosen && contrast { shape.strokeBorder(.look(.accent), lineWidth: 1).allowsHitTesting(false) }
                }
        }
        .onHover { hovered = $0 }
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: DesignScale.controlRadius, style: .continuous) }
}

/// What a section, a settings page, Settings and the way back look like in a row: a symbol and a name.
struct SidebarLabel: View {
    let title: String
    let symbol: String
    var chosen = false
    var quiet = false
    /// The Beta tag at the row's end, for meetings only (#267, D-134).
    var beta = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 14))
                .foregroundStyle(.look(chosen ? .accent : .textSecondary))
                // One width for every symbol, so the names line up.
                .frame(width: 18)
                .accessibilityHidden(true)
            // The name and its tag 4 pt apart at the least, so German "Besprechungen" stays whole (#267).
            HStack(spacing: 0) {
                Text(verbatim: title)
                    .font(.look(chosen ? .rowLabel : .body))
                    .foregroundStyle(.look(quiet ? .textSecondary : .textPrimary))
                    .lineLimit(1)
                    .layoutPriority(1)
                if beta {
                    Spacer(minLength: DesignScale.xs)
                    BetaTag(onChosen: chosen).uiProbe("beta.sidebar", item: title)
                }
            }
        }
    }
}
