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

/// The headers' and settings' menus, for `demo check` (#236, #248): it reads their groups, and clicks the button `anchor` gives
/// to open the real menu on the unseen stage.
@MainActor
enum RowMenuHooks {
    static var header: [String: () -> [[RowAction]]] = [:]
    static var anchor: [String: () -> NSView?] = [:]
}

extension RowAction.Key {
    /// The key as the menu shows it at the item's right.
    var symbol: String {
        switch self {
        case .edit: return "↩"
        case .copy: return "⌘C"
        case .delete: return "⌫"
        }
    }
}

/// A row's menu: the groups of its actions with dividers between them, built anew each time it opens, shown as Murmeli's own
/// menu (#228, D-128; macOS's `NSMenu` before). Delete or Remove is the last item behind a divider, in the danger color: the light
/// accent under the pointer keeps it readable (D-118's plain title is no longer needed).
@MainActor
final class RowMenu {
    private let groups: () -> [[RowAction]]

    init(_ groups: @escaping () -> [[RowAction]]) {
        self.groups = groups
    }

    /// The lines and what each item runs, as the menu shows them now.
    func content() -> (entries: [MenuModel.Entry], actions: [Int: () -> Void]) {
        var lines: [[(MenuModel.Entry, (() -> Void)?)]] = []
        for group in groups() {
            lines.append(group.map { action in
                if action.isHeader { return (.title(action.title), nil) }
                let item = MenuModel.Item(title: action.title, key: action.key?.symbol, isOff: action.isOff,
                                          isDestructive: action.isDestructive, isChecked: action.isChecked)
                return (.item(item), action.run)
            })
        }
        // The lines as `MenuModel.entries` lays them out; every line but a divider is one of the groups' lines, in order.
        let entries = MenuModel.entries(lines.map { $0.map(\.0) })
        var runs = lines.joined().map(\.1).makeIterator()
        var actions: [Int: () -> Void] = [:]
        for (index, entry) in entries.enumerated() where entry != .divider {
            if let run = runs.next() ?? nil { actions[index] = run }
        }
        return (entries, actions)
    }

    /// The menu, made but not shown.
    func make() -> LookMenu {
        let (entries, actions) = content()
        return LookMenu(entries: entries, actions: actions)
    }

    @discardableResult
    /// Opens the menu under a button: its right edge on a … button's, its left edge on a button with words (#248).
    func open(below view: NSView, alignRight: Bool = true) -> LookMenu? {
        guard let window = view.window else { return nil }
        let menu = make()
        let anchor = window.convertToScreen(view.convert(view.bounds, to: nil))
        menu.show(anchor: anchor, alignRight: alignRight, over: window)
        return menu
    }

    /// Opens the menu at a point of a window, as a right-click does, and follows the pointer while the button is held (AC8).
    @discardableResult
    func open(at event: NSEvent, in window: NSWindow, tracking: Bool = true) -> LookMenu? {
        let menu = make()
        let point = window.convertPoint(toScreen: event.locationInWindow)
        menu.show(anchor: CGRect(origin: point, size: .zero), alignRight: false, over: window)
        if tracking, menu.isOpen, [.rightMouseDown, .leftMouseDown].contains(event.type) { menu.track(from: event, in: window) }
        return menu
    }
}

/// A button that opens Murmeli's menu under itself: a row's or a header's … button, or, with a `title`, a button with words such
/// as Add language and Add app (#248, D-128). `hook` names it for `demo check`.
struct RowMoreButton: View {
    /// What VoiceOver calls it.
    let label: Text
    var title: LocalizedStringKey?
    var hook: String?
    let groups: () -> [[RowAction]]
    @State private var anchor = Anchor()

    var body: some View {
        Button { open() } label: {
            if let title { Text(title) } else { Image(systemName: "ellipsis") }
        }
        .buttonStyle(.look(title == nil ? .symbol : .normal))
        .fixedSize()
        .modifier(MoreHelp(shown: title == nil))
        .accessibilityLabel(label)
        .background(AnchorView(anchor: anchor) {
            // Each time the button is drawn anew, so the checks read the menu as it is now; a closed window kept in memory doesn't.
            guard UIProbe.isRecording, let hook, anchor.view?.window?.isVisible != false else { return }
            RowMenuHooks.header[hook] = groups
            RowMenuHooks.anchor[hook] = { [anchor] in anchor.view }
        })
    }

    private func open() {
        guard let view = anchor.view else { return }
        RowMenu(groups).open(below: view, alignRight: title == nil)
    }

    /// "More" as the … button's help; a button with words says what it does itself.
    private struct MoreHelp: ViewModifier {
        let shown: Bool
        func body(content: Content) -> some View {
            if shown { content.help(Text("More")) } else { content }
        }
    }

    private final class Anchor { weak var view: NSView? }

    private struct AnchorView: NSViewRepresentable {
        let anchor: Anchor
        var updated: () -> Void = {}
        func makeNSView(context: Context) -> NSView {
            let view = NSView()
            anchor.view = view
            updated()
            return view
        }
        func updateNSView(_ view: NSView, context: Context) {
            anchor.view = view
            updated()
        }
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

        /// A right-click or Control-click opens Murmeli's menu at the pointer (#228, D-128); nothing goes on to the responder
        /// chain, so macOS's text menu never shows on a row.
        override func rightMouseDown(with event: NSEvent) { openMenu(event) }

        override func mouseDown(with event: NSEvent) {
            if event.modifierFlags.contains(.control) { openMenu(event) } else { super.mouseDown(with: event) }
        }

        private func openMenu(_ event: NSEvent) {
            guard let window else { return }
            clicked(.menu)
            RowMenu(groups).open(at: event, in: window)
        }

        /// VoiceOver's "show menu": under the row.
        override func accessibilityPerformShowMenu() -> Bool {
            RowMenu(groups).open(below: self)
            return true
        }
    }
}

/// A table whose rows open Murmeli's menu on a right-click or Control-click (#228, D-128): the row is worked out from the click
/// and chosen by `rowActions` as it likes. A right-click follows the pointer while the button is held; a Control-click opens the
/// menu once the click is over. `mouseDown` stays AppKit's: a table that overrides it chooses rows differently on newer macOS.
class RowMenuTableView: NSTableView {
    /// The groups for the row clicked; -1 when the click was below the last row.
    var rowActions: (Int) -> [[RowAction]] = { _ in [] }

    override func rightMouseDown(with event: NSEvent) { openRowMenu(event, tracking: true) }

    /// AppKit asks for a Control-click's menu before the click goes on, and for VoiceOver's "show menu" with an event of its own:
    /// both open Murmeli's menu once the event is over.
    override func menu(for event: NSEvent) -> NSMenu? {
        // A right-click is `rightMouseDown`'s, which follows the pointer; AppKit may ask here for it too.
        if event.type != .rightMouseDown {
            DispatchQueue.main.async { [weak self] in self?.openRowMenu(event, tracking: false) }
        }
        return nil
    }

    private func openRowMenu(_ event: NSEvent, tracking: Bool) {
        guard let window else { return }
        let row = self.row(at: convert(event.locationInWindow, from: nil))
        // VoiceOver's event may point at no row: then the menu is the chosen row's, under it.
        if row < 0, !event.type.isMouseClick, selectedRow >= 0 {
            let groups = rowActions(selectedRow)
            guard !groups.joined().isEmpty, let view = rowView(atRow: selectedRow, makeIfNecessary: false) else { return }
            RowMenu { groups }.open(below: view)
            return
        }
        let groups = rowActions(row)
        guard !groups.joined().isEmpty else { return }
        RowMenu { groups }.open(at: event, in: window, tracking: tracking)
    }
}

private extension NSEvent.EventType {
    var isMouseClick: Bool { [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(self) }
}
