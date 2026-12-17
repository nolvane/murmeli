import AppKit
import MurmeliKit
import SwiftUI

/// A choice out of a list (#213, D-108, the design system's Picker): the flat surface is drawn here, and a transparent
/// `NSPopUpButton` over it takes the keyboard and is what VoiceOver reads, a pop-up button with its name and chosen value.
/// What would open macOS's menu (a click, Space, the arrows, typing, VoiceOver's press) opens Murmeli's own menu under it
/// instead, with the chosen one checked (#249, D-128).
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
            .uiProbeValue("popup.open", value: open ? "yes" : "no")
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
        button.cell = InvisiblePopUpCell(textCell: "", pullsDown: false)
        button.opener = { [weak coordinator = context.coordinator, weak button] in
            guard let coordinator, let button else { return nil }
            return coordinator.open(under: button)
        }
        button.typed = { [weak coordinator = context.coordinator, weak button] event in
            guard let coordinator, let button else { return }
            coordinator.typeSelect(event, in: button)
        }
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
        private weak var menu: LookMenu?
        private var typed = ""
        private var typedAt = Date.distantPast

        /// The choices as menu lines, the chosen one checked.
        private func rows(chosen: (Int, Int)?) -> [[RowAction]] {
            groups.enumerated().map { group, titles in
                titles.enumerated().map { index, title in
                    RowAction(title: title, isChecked: chosen.map { $0 == (group, index) } ?? false) { [weak self] in
                        self?.choose(group, index)
                    }
                }
            }
        }

        private func chosen(in button: NSPopUpButton) -> (Int, Int)? {
            (button.selectedItem?.representedObject as? Position).map { ($0.group, $0.index) }
        }

        /// Letters typed on the closed pop-up choose the next choice that starts with them, without opening the menu, as macOS's
        /// pop-up does; letters within a second add up.
        func typeSelect(_ event: NSEvent, in button: NSPopUpButton) {
            guard button.isEnabled, let characters = event.characters else { return }
            if Date().timeIntervalSince(typedAt) > 1 { typed = "" }
            typed += characters
            typedAt = Date()
            let (entries, actions) = RowMenu { [rows] in rows(self.chosen(in: button)) }.content()
            let from = entries.firstIndex { $0.item?.isChecked == true }
            // Typing one letter again moves on to the next choice with it, from the chosen one.
            guard let index = MenuModel.match(typed, from: from, in: entries), index != from || typed.count > 1 else { return }
            actions[index]?()
        }

        /// Murmeli's menu under the pop-up, left edges together and at least as wide, the chosen one checked and marked. A second
        /// open closes it. An offered meeting reminder, which leaves the keys with the app in front, takes them while its menu is
        /// open, without activating Murmeli, so the arrows, Return and Esc reach the menu and not that app.
        @discardableResult
        func open(under button: NSPopUpButton) -> LookMenu? {
            if let menu, menu.isOpen {
                menu.close()
                return nil
            }
            guard button.isEnabled, let window = button.window else { return nil }
            let lines = rows(chosen: chosen(in: button))
            let menu = RowMenu { lines }.make()
            menu.minimumWidth = button.bounds.width
            menu.didClose = { [weak self] in self?.opened(false) }
            menu.show(anchor: window.convertToScreen(button.convert(button.bounds, to: nil)), alignRight: false, over: window)
            guard menu.isOpen else { return nil }
            self.menu = menu
            opened(true)
            menu.mark(menu.entries.firstIndex { $0.item?.isChecked == true })
            if window is NSPanel, window.canBecomeKey, !window.isKeyWindow {
                // Never on `demo check`'s stage, which must not take the keyboard from the app you use (#190, D-98): there the
                // check reads that it would.
                UIProbe.saw("popup.takesKeys", item: "panel")
                if WindowStage.area == nil { window.makeKey() }
            }
            return menu
        }

        @objc func chose(_ sender: NSPopUpButton) {
            guard let position = sender.selectedItem?.representedObject as? Position else { return }
            choose(position.group, position.index)
        }

        func menuWillOpen(_ menu: NSMenu) { opened(true) }
        func menuDidClose(_ menu: NSMenu) { opened(false) }
    }
}

/// Draws nothing: its surface is SwiftUI's. Says when it gets and loses the keyboard. Opens Murmeli's menu where macOS's
/// would open (#249).
final class InvisiblePopUpButton: NSPopUpButton {
    var focusChanged: (Bool) -> Void = { _ in }
    /// Opens Murmeli's menu, or closes it when it is open.
    var opener: () -> LookMenu? = { nil }
    /// A letter typed on the closed pop-up.
    var typed: (NSEvent) -> Void = { _ in }

    override func draw(_ dirtyRect: NSRect) {}

    /// A click leaves the menu open; a press, a drag to a choice and a release choose it, as macOS's pop-up does.
    override func mouseDown(with event: NSEvent) {
        guard isEnabled, let window, let menu = opener() else { return }
        menu.track(from: event, in: window)
    }

    override func performClick(_ sender: Any?) {
        guard isEnabled else { return }
        _ = opener()
    }

    /// VoiceOver may act on the button as well as on its cell.
    override func accessibilityPerformShowMenu() -> Bool {
        guard isEnabled else { return false }
        _ = opener()
        return true
    }

    override func accessibilityPerformPress() -> Bool { accessibilityPerformShowMenu() }

    /// As macOS's pop-up: Space and the up and down arrows open the menu; a letter chooses the first choice starting with it,
    /// without opening it. Every other key (Tab, Return, Esc, ⌘ shortcuts) goes on as before.
    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.numericPad, .function, .capsLock, .shift])
        let characters = event.charactersIgnoringModifiers ?? ""
        let isLetter = !characters.isEmpty && characters.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) }
        guard isEnabled, modifiers.isEmpty, [49, 125, 126].contains(event.keyCode) || isLetter else {
            return super.keyDown(with: event)
        }
        if isLetter { typed(event) } else { _ = opener() }
    }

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

/// The pop-up's cell, which VoiceOver reads and presses: its press and "show menu" open Murmeli's menu (#249).
final class InvisiblePopUpCell: NSPopUpButtonCell {
    override func accessibilityPerformPress() -> Bool { open() }
    override func accessibilityPerformShowMenu() -> Bool { open() }

    override func performClick(withFrame frame: NSRect, in controlView: NSView) {
        _ = open()
    }

    private func open() -> Bool {
        guard let button = controlView as? InvisiblePopUpButton, button.isEnabled else { return false }
        _ = button.opener()
        return true
    }
}
