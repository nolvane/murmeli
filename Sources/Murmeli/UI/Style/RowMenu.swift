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
    /// Deletes or removes.
    var isDestructive = false
    let run: () -> Void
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
            for action in group { addItem(Item(action)) }
        }
    }

    /// Red text would not read on the chosen line's accent color.
    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        for case let row as Item in items { row.color(highlighted: row === item) }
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
            color(highlighted: false)
        }

        @available(*, unavailable)
        required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

        fileprivate func color(highlighted: Bool) {
            guard action_.isDestructive, isEnabled else { return }
            attributedTitle = highlighted ? nil
                : NSAttributedString(string: title, attributes: [.foregroundColor: NSColor.look(.danger), .font: NSFont.menuFont(ofSize: 0)])
        }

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

extension View {
    /// A right-click anywhere on the row opens its menu, also on text that can be marked, which would show macOS's text menu; and
    /// `clicked` hears of every click on the row without taking it, so the text stays markable.
    func rowMenu(clicked: @escaping (_ dragged: Bool) -> Void = { _ in }, _ groups: @escaping () -> [[RowAction]]) -> some View {
        overlay(RowClicks(clicked: clicked, groups: groups))
            .accessibilityActions {
                ForEach(Array(groups().joined().filter { !$0.isOff }.enumerated()), id: \.offset) { _, action in
                    Button(action.title, action: action.run)
                }
            }
    }
}

/// Over a row: takes right-clicks and Control-clicks only.
struct RowClicks: NSViewRepresentable {
    let clicked: (Bool) -> Void
    let groups: () -> [[RowAction]]

    func makeNSView(context: Context) -> Catcher { Catcher() }

    func updateNSView(_ view: Catcher, context: Context) {
        view.clicked = clicked
        view.groups = groups
    }

    final class Catcher: NSView {
        var clicked: (Bool) -> Void = { _ in }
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

        /// Once the button is up again: a click, or text marked by dragging.
        private func watchUp(from down: NSEvent) {
            guard lifted == nil else { return }
            lifted = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { [weak self] up in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let lifted = self.lifted { NSEvent.removeMonitor(lifted) }
                    self.lifted = nil
                    let dragged = hypot(up.locationInWindow.x - down.locationInWindow.x, up.locationInWindow.y - down.locationInWindow.y) > 3
                    DispatchQueue.main.async { self.clicked(dragged) }
                }
                return up
            }
        }

        override func viewWillMove(toWindow window: NSWindow?) {
            super.viewWillMove(toWindow: window)
            if window == nil, let lifted {
                NSEvent.removeMonitor(lifted)
                self.lifted = nil
            }
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            clicked(false)
            return RowMenu(groups)
        }
    }
}
