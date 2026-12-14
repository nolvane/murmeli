import AppKit
import MurmeliKit
import SwiftUI

/// A choice out of a list (#213, D-108, the design system's Picker): the flat surface is drawn here, and a transparent
/// `NSPopUpButton` over it does the work, so the menu with its check, the keyboard, typing the first letters and VoiceOver
/// are macOS's own.
struct LookPopUp<Value: Hashable>: View {
    struct Choice {
        let title: String
        let value: Value

        init(_ title: String, _ value: Value) {
            self.title = title
            self.value = value
        }
    }

    /// Read by VoiceOver, and the row's name where there is no row.
    let label: String
    @Binding var selection: Value
    /// The choices, a line between two groups.
    let groups: [[Choice]]
    /// The same width for every pop-up menu of a table; as wide as the widest choice without it.
    var width: CGFloat?

    @State private var hovered = false
    @State private var focused = false
    @State private var open = false
    @Environment(\.isEnabled) private var isEnabled

    init(_ label: String, selection: Binding<Value>, groups: [[Choice]], width: CGFloat? = nil) {
        self.label = label
        _selection = selection
        self.groups = groups.filter { !$0.isEmpty }
        self.width = width
    }

    init(_ label: String, selection: Binding<Value>, choices: [Choice], width: CGFloat? = nil) {
        self.init(label, selection: selection, groups: [choices], width: width)
    }

    private var chosen: String { groups.joined().first { $0.value == selection }?.title ?? "" }

    var body: some View {
        let natural = width ?? LookPopUpFace.width(for: groups.joined().map(\.title))
        LookPopUpFace(title: chosen, hovered: hovered, open: open, focused: focused)
            .frame(minWidth: min(natural, LookPopUpFace.minimumWidth), idealWidth: natural, maxWidth: natural)
            .overlay {
                PopUpControl(label: label, groups: groups.map { $0.map(\.title) }, chosen: position(of: selection),
                             isEnabled: isEnabled, focused: $focused, open: $open) { group, index in
                    selection = groups[group][index].value
                }
            }
            .onHover { hovered = $0 }
    }

    private func position(of value: Value) -> (group: Int, index: Int)? {
        for (group, choices) in groups.enumerated() {
            if let index = choices.firstIndex(where: { $0.value == value }) { return (group, index) }
        }
        return nil
    }
}

/// A pop-up menu's surface in a state, for the control and for the pictures of all states.
struct LookPopUpFace: View {
    let title: String
    var hovered = false
    var open = false
    var focused = false
    @Environment(\.isEnabled) private var isEnabled

    static let minimumWidth: CGFloat = 120
    private static let leading: CGFloat = DesignScale.m
    private static let gap: CGFloat = 10
    private static let chevron: CGFloat = 12
    private static let trailing: CGFloat = DesignScale.s

    /// What the title has of a pop-up menu's width.
    static func titleRoom(in width: CGFloat) -> CGFloat { width - leading - gap - chevron - trailing }

    static func titleWidth(_ title: String) -> CGFloat {
        (title as NSString).size(withAttributes: [.font: NSFont.look(.body)]).width.rounded(.up)
    }

    /// Wide enough for the widest title.
    static func width(for titles: [String]) -> CGFloat {
        let widest = titles.map(titleWidth).max() ?? 0
        return max(minimumWidth, widest + leading + gap + chevron + trailing)
    }

    var body: some View {
        HStack(spacing: 0) {
            Text(verbatim: title)
                .font(.look(.body))
                .foregroundStyle(.look(.textPrimary))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: Self.gap)
            Image(systemName: "chevron.down")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.look(.textSecondary))
                .frame(width: Self.chevron)
        }
        .padding(.leading, Self.leading)
        .padding(.trailing, Self.trailing)
        .frame(height: DesignScale.controlHeight)
        .modifier(ControlGround(fill: open ? .fillPressed : hovered && isEnabled ? .fillHover : .fillControl))
        .focusRing(focused && isEnabled, probe: "popup")
        .opacity(isEnabled ? 1 : disabledOpacity)
        .accessibilityHidden(true)
    }
}

/// The pop-up button that works under the drawn surface.
private struct PopUpControl: NSViewRepresentable {
    let label: String
    let groups: [[String]]
    let chosen: (group: Int, index: Int)?
    let isEnabled: Bool
    @Binding var focused: Bool
    @Binding var open: Bool
    let choose: (_ group: Int, _ index: Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> InvisiblePopUpButton {
        let button = InvisiblePopUpButton(frame: .zero, pullsDown: false)
        button.isBordered = false
        button.focusRingType = .none
        button.font = .look(.body)
        button.autoenablesItems = false
        button.target = context.coordinator
        button.action = #selector(Coordinator.chose(_:))
        button.menu?.delegate = context.coordinator
        // The drawn surface decides the size.
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return button
    }

    func updateNSView(_ button: InvisiblePopUpButton, context: Context) {
        let coordinator = context.coordinator
        coordinator.choose = choose
        coordinator.opened = { open = $0 }
        button.focusChanged = { focused = $0 }
        if coordinator.groups != groups {
            coordinator.groups = groups
            button.removeAllItems()
            for (group, titles) in groups.enumerated() {
                if group > 0 { button.menu?.addItem(.separator()) }
                for (index, title) in titles.enumerated() {
                    // Through the menu: the button's own `addItem` takes away an item with the same title.
                    let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                    item.representedObject = Coordinator.Position(group: group, index: index)
                    button.menu?.addItem(item)
                }
            }
        }
        let item = button.itemArray.first {
            guard let chosen, let position = $0.representedObject as? Coordinator.Position else { return false }
            return position.group == chosen.group && position.index == chosen.index
        }
        if button.selectedItem !== item { button.select(item) }
        if button.isEnabled != isEnabled { button.isEnabled = isEnabled }
        button.setAccessibilityLabel(label)
    }

    /// As large as the surface it covers.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: InvisiblePopUpButton, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: LookPopUpFace.minimumWidth, height: DesignScale.controlHeight))
    }

    @MainActor
    final class Coordinator: NSObject, NSMenuDelegate {
        final class Position: NSObject {
            let group: Int
            let index: Int
            init(group: Int, index: Int) {
                self.group = group
                self.index = index
            }
        }

        var groups: [[String]] = []
        var choose: (Int, Int) -> Void = { _, _ in }
        var opened: (Bool) -> Void = { _ in }

        @objc func chose(_ sender: NSPopUpButton) {
            guard let position = sender.selectedItem?.representedObject as? Position else { return }
            choose(position.group, position.index)
        }

        func menuWillOpen(_ menu: NSMenu) { opened(true) }
        func menuDidClose(_ menu: NSMenu) { opened(false) }
    }
}

/// Draws nothing: its surface is SwiftUI's. Says when it gets and loses the keyboard.
final class InvisiblePopUpButton: NSPopUpButton {
    var focusChanged: (Bool) -> Void = { _ in }

    override func draw(_ dirtyRect: NSRect) {}

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { report(true) }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { report(false) }
        return resigned
    }

    /// After the update that moved the keyboard, which may be SwiftUI's own.
    private func report(_ focused: Bool) {
        DispatchQueue.main.async { [weak self] in self?.focusChanged(focused) }
    }
}
