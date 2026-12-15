import AppKit
import MurmeliKit
import SwiftUI

/// One thing a row can do (#216, D-115, the design system's Row menu). The right-click menu, the … button and VoiceOver's actions
/// are made from the same list, so they always offer the same.
struct RowAction {
    /// The key that does the same while the row is chosen, shown in the menu.
    enum Key {
        case edit, copy, delete
    }

    let title: String
    var key: Key?
    /// Can't act now: shown, but off.
    var isOff = false
    /// Deletes or removes: the last item, behind a divider, in the menu's own text color (D-118).
    var isDestructive = false
    /// A checkmark before the title: on or off. Nil shows none (#236).
    var isChecked: Bool?
    /// A group's title, which does nothing (#236): `RowAction.header(_:)`.
    var isHeader = false
    let run: () -> Void

    /// A group's title, drawn as macOS draws a menu's section title.
    static func header(_ title: String) -> RowAction { RowAction(title: title, isHeader: true) {} }
}

/// The headers' menus, for `demo check` (#236): an open menu tracks the mouse until it closes, so the check reads the groups.
@MainActor
enum RowMenuHooks {
    static var header: [String: () -> [[RowAction]]] = [:]
}

/// A row's menu: the groups of its actions with dividers between them, built anew each time it opens.
@MainActor
final class RowMenu: NSMenu, NSMenuDelegate {
    private let groups: () -> [[RowAction]]

    init(_ groups: @escaping () -> [[RowAction]]) {
        self.groups = groups
        super.init(title: "")
        autoenablesItems = false
        delegate = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func menuNeedsUpdate(_ menu: NSMenu) {
        removeAllItems()
        for (index, group) in groups().filter({ !$0.isEmpty }).enumerated() {
            if index > 0 { addItem(.separator()) }
            for action in group { addItem(action.isHeader ? .sectionHeader(title: action.title) : Item(action)) }
        }
    }

    /// Opens the menu under a … button.
    func open(below view: NSView) {
        popUp(positioning: nil, at: NSPoint(x: 0, y: view.isFlipped ? view.bounds.maxY + 4 : -4), in: view)
    }

    /// Runs its action. Its key is shown, not listened to: the list that has the keyboard does that.
    final class Item: NSMenuItem {
        private let action_: RowAction

        init(_ action: RowAction) {
            action_ = action
            super.init(title: action.title, action: #selector(runAction), keyEquivalent: "")
            target = self
            isEnabled = !action.isOff
            switch action.key {
            case .edit:
                keyEquivalent = "\r"
                keyEquivalentModifierMask = []
            case .copy:
                keyEquivalent = "c"
                keyEquivalentModifierMask = .command
            case .delete:
                keyEquivalent = "\u{8}"
                keyEquivalentModifierMask = []
            case nil: break
            }
            if let checked = action.isChecked { state = checked ? .on : .off }
            // No red: macOS 27 doesn't redraw an item whose title changes while the pointer is on it, so a red title stayed red on
            // the accent color and couldn't be read (#236, D-118).
        }

        @available(*, unavailable)
        required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

        /// For `demo check` (#236).
        var isDestructive: Bool { action_.isDestructive }

        @objc private func runAction() { action_.run() }
    }
}

/// The … button of a SwiftUI row.
struct RowMoreButton: View {
    /// What VoiceOver calls it.
    let label: Text
    let groups: () -> [[RowAction]]
    @State private var anchor = Anchor()

    var body: some View {
        Button {
            if let view = anchor.view { RowMenu(groups).open(below: view) }
        } label: { Image(systemName: "ellipsis") }
            .buttonStyle(.look(.symbol))
            .help(Text("More"))
            .accessibilityLabel(label)
            .background(AnchorView(anchor: anchor))
    }

    private final class Anchor { weak var view: NSView? }

    private struct AnchorView: NSViewRepresentable {
        let anchor: Anchor
        func makeNSView(context: Context) -> NSView {
            let view = NSView()
            anchor.view = view
            return view
        }
        func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
    }
}

/// What happened on a row, as `RowClicks` hears it.
enum RowClick {
    /// A click: the row is chosen, and its list takes the keyboard.
    case click
    /// Text marked by dragging or by a double or triple click: ⌘C is the text's.
    case marked
    /// A right-click or Control-click opened the menu: the row is chosen, the keyboard stays where it was.
    case menu
}

extension View {
    /// A right-click anywhere on the row opens its menu, also on text that can be marked, which would show macOS's text menu; and
    /// `clicked` hears of every click on the row without taking it, so the text stays markable. VoiceOver's actions are
    /// `rowActions`, on the element VoiceOver reads as the row.
    func rowMenu(clicked: @escaping (RowClick) -> Void = { _ in }, _ groups: @escaping () -> [[RowAction]]) -> some View {
        overlay(RowClicks(clicked: clicked, groups: groups))
    }

    /// The row's actions for VoiceOver, the same as its menu's.
    func rowActions(_ groups: @escaping () -> [[RowAction]]) -> some View {
        accessibilityActions {
            ForEach(Array(groups().joined().filter { !$0.isOff && !$0.isHeader }.enumerated()), id: \.offset) { _, action in
                Button(action.title, action: action.run)
            }
        }
    }
}

/// Over a row: takes right-clicks and Control-clicks only.
struct RowClicks: NSViewRepresentable {
    let clicked: (RowClick) -> Void
    let groups: () -> [[RowAction]]

    func makeNSView(context: Context) -> Catcher { Catcher() }

    func updateNSView(_ view: Catcher, context: Context) {
        view.clicked = clicked
        view.groups = groups
    }

    final class Catcher: NSView {
        var clicked: (RowClick) -> Void = { _ in }
        var groups: () -> [[RowAction]] = { [] }
        private var lifted: Any?

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard bounds.contains(convert(point, from: superview)), let event = NSApp.currentEvent, event.window === window else { return nil }
            switch event.type {
            case .rightMouseDown: return self
            case .leftMouseDown where event.modifierFlags.contains(.control): return self
            case .leftMouseDown:
                watchUp(from: event)
                return nil
            default: return nil
            }
        }

        /// Once the button is up again: a click, or text marked by dragging or by a double or triple click. A pop-up menu or
        /// other control that tracks the mouse itself keeps the mouse-up from the app's monitors; then the next mouse-down
        /// ends the watch, so a later click elsewhere never counts for this row.
        private func watchUp(from down: NSEvent) {
            stopWatching()
            lifted = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp, .leftMouseDown]) { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.stopWatching()
                    guard event.type == .leftMouseUp else { return }
                    let dragged = hypot(event.locationInWindow.x - down.locationInWindow.x,
                                        event.locationInWindow.y - down.locationInWindow.y) > 3
                    let click: RowClick = dragged || down.clickCount > 1 ? .marked : .click
                    DispatchQueue.main.async { self.clicked(click) }
                }
                return event
            }
        }

        private func stopWatching() {
            if let lifted { NSEvent.removeMonitor(lifted) }
            lifted = nil
        }

        override func viewWillMove(toWindow window: NSWindow?) {
            super.viewWillMove(toWindow: window)
            if window == nil { stopWatching() }
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            clicked(.menu)
            return RowMenu(groups)
        }
    }
}
