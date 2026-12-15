import AppKit
import MurmeliKit
import SwiftUI

/// A list inside a settings page (#215, D-112, the design system's List table): a box with a hairline, a header row and a row
/// per entry. As long as its entries, so the page scrolls and never the box. Plain stacks instead of a `List`, which would
/// scroll by itself and warn about its table (D-67).
struct ListTable<Rows: View>: View {
    let title: LocalizedStringKey
    var valueTitle: LocalizedStringKey?
    let isEmpty: Bool
    /// What an entry does, the only line of an empty box.
    let emptyText: LocalizedStringKey
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(spacing: 0) {
            if isEmpty {
                Text(emptyText)
                    .foregroundStyle(.look(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: ListMeasure.row, alignment: .leading)
                    .padding(.horizontal, DesignScale.m)
                    .padding(.vertical, DesignScale.xs)
                    .uiProbe("list.empty")
            } else {
                HStack(spacing: DesignScale.m) {
                    Text(title)
                    Spacer(minLength: DesignScale.s)
                    if let valueTitle {
                        Text(valueTitle)
                            .padding(.trailing, DesignScale.controlHeight + DesignScale.s + DesignScale.m)
                    }
                }
                .font(.look(.caption))
                .foregroundStyle(.look(.textSecondary))
                .padding(.horizontal, DesignScale.m)
                .frame(height: ListMeasure.header)
                .accessibilityHidden(true)
                rows
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: DesignScale.groupRadius, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: DesignScale.groupRadius, style: .continuous).strokeBorder(.look(.separator)) }
        .accessibilityElement(children: .contain)
    }
}

enum ListMeasure {
    static let header: CGFloat = 34
    static let row: CGFloat = 46
    static let icon: CGFloat = 24
}

/// One entry of a `ListTable`: its icon and name, its value's menu, and everything it can do in three ways: the … button, a
/// right-click and the Delete key while the row is chosen.
struct ListRow<Value: View>: View {
    var icon: Image?
    let name: String
    /// Off for an entry that has to stay.
    var canRemove = true
    /// Brings the row into view once it is there: a new entry.
    var reveals = false
    let remove: () -> Void
    @ViewBuilder let value: Value

    @FocusState private var focused: Bool
    @State private var hovered = false
    @Environment(\.isEnabled) private var isEnabled
    @ObservedObject private var input = LastInput.shared

    var body: some View {
        VStack(spacing: 0) {
            RowDivider()
            HStack(spacing: DesignScale.m) {
                // A click on the row chooses it (`rowMenu`), so the Delete key removes the one you clicked. The name is a
                // button too, as SwiftUI gives a focusable view the focus by click only while "Keyboard navigation" is on;
                // the row itself is what the keyboard reaches. In a list that is off, the name stays plain text at full strength,
                // so it can still be read (#215, AC17).
                if isEnabled {
                    Button { focused = true } label: { label }
                        .buttonStyle(.look(.plain))
                        .focusable(false)
                        .help(Text(verbatim: name))
                        .accessibilityHidden(true)
                } else {
                    // The row's own label already names it for VoiceOver.
                    label.help(Text(verbatim: name)).accessibilityHidden(true)
                }
                value
                RowMoreButton(label: Text("More for \(name)"), groups: actions)
                    .padding(.leading, -DesignScale.xs)
            }
            .padding(.horizontal, DesignScale.m)
            .frame(minHeight: ListMeasure.row - 1)
            .background {
                if let ground = RowGround.color(selected: focused, hovered: hovered, keyboard: input.isKeyboard) {
                    Rectangle().fill(.look(ground))
                }
            }
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .focusable(interactions: .edit)
        .focused($focused)
        .focusEffectDisabled()
        // Not while the list is off, which a key and VoiceOver's action would otherwise get past.
        .onDeleteCommand { if canRemove, isEnabled { remove() } }
        .background(RowReveal(reveals: reveals))
        // A right-click leaves the keyboard where it was: the menu acts on its own row.
        .rowMenu(clicked: { if $0 == .click { focused = true } }, actions)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: name))
        .rowActions(actions)
        .uiProbe("list.row", item: name)
        .uiProbeFrame("list.row", item: name)
        .uiProbeFrame("list.row.page", item: name, in: .named(SettingsPageSpace.name))
    }

    /// The row's icon and name.
    private var label: some View {
        HStack(spacing: DesignScale.m) {
            if let icon {
                icon.resizable().scaledToFit().frame(width: ListMeasure.icon, height: ListMeasure.icon)
                    .accessibilityHidden(true)
            }
            Text(verbatim: name)
                .font(.look(.rowLabel))
                .foregroundStyle(.look(.textPrimary))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: DesignScale.s)
        }
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    /// Off while the list is off, so the menu and VoiceOver's action don't get past it either.
    private func actions() -> [[RowAction]] {
        [[RowAction(title: String(localized: "Remove"), key: .delete, isOff: !canRemove || !isEnabled, isDestructive: true,
                    run: remove)]]
    }
}

/// Behind a new row: scrolls the page to it. The page learns its new height a moment after the row is there, so it is tried
/// again until the row is in view, for at most a second.
struct RowReveal: NSViewRepresentable {
    let reveals: Bool

    func makeNSView(context: Context) -> NSView { Probe() }

    func updateNSView(_ view: NSView, context: Context) {
        (view as? Probe)?.reveals = reveals
    }

    final class Probe: NSView {
        var reveals = false {
            didSet { if reveals, !oldValue { bring(attempts: 10) } }
        }

        private func bring(attempts: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                guard let self, self.reveals else { return }
                if self.window != nil, self.bounds.height > 0 {
                    let wanted = self.bounds.insetBy(dx: 0, dy: -DesignScale.xl)
                    self.scrollToVisible(wanted)
                    if self.visibleRect.height > self.bounds.height - 1 { return }
                }
                if attempts > 1 { self.bring(attempts: attempts - 1) }
            }
        }
    }
}

/// A list's heading: its name, its info button and, at the right end, its one Add button.
struct ListHeading<Add: View>: View {
    let title: LocalizedStringKey
    let topic: HelpTopic
    @ViewBuilder let add: Add

    init(_ title: LocalizedStringKey, _ topic: HelpTopic, @ViewBuilder add: () -> Add) {
        self.title = title
        self.topic = topic
        self.add = add()
    }

    var body: some View {
        HStack(spacing: DesignScale.s) {
            HeadingWithHelp(title, topic)
            Spacer(minLength: DesignScale.s)
            add.font(.look(.rowLabel))
        }
    }
}
