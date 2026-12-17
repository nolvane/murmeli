import AppKit
import MurmeliKit
import SwiftUI

/// Murmeli's own menu (#228, D-128, the design system's Menu): a card on the raised surface with large corners and the Undo
/// message's shadow, items in the app's type, the one under the pointer or chosen with the keys on the light accent. It is a
/// borderless panel that never becomes key and never activates Murmeli (`demo check`'s unseen stage, D-98, and the meeting bar
/// over another app), so the window under it keeps its keyboard focus: the keys reach the menu through a local monitor while it
/// is open. What it shows, how it moves and where it opens are `MenuModel` (MurmeliKit).
@MainActor
final class LookMenu {
    /// The menu that is open, at most one: kept here while it is open, as nothing else holds it.
    private(set) static var shown: LookMenu?

    let entries: [MenuModel.Entry]
    private let actions: [Int: () -> Void]
    private let state: LookMenuState
    private let panel: LookMenuPanel
    private let container: LookMenuContainer
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private weak var parent: NSWindow?
    private var typed = ""
    private var typedAt = Date.distantPast
    /// When it opened, so a quick right-click leaves it open while a press, drag and release runs an item.
    private var openedAt = Date()
    private(set) var isOpen = false
    /// Called once it closed, whether an item ran or not.
    var didClose: () -> Void = {}
    /// At least as wide as this: a pop-up menu's menu is as wide as the pop-up (#249).
    var minimumWidth: CGFloat = 0

    /// Room around the card for its shadow.
    static let shadowRoom: CGFloat = 16

    init(entries: [MenuModel.Entry], actions: [Int: () -> Void]) {
        self.entries = entries
        self.actions = actions
        state = LookMenuState(entries: entries)
        panel = LookMenuPanel()
        container = LookMenuContainer()
        container.menu_ = self
        let host = NSHostingView(rootView: LookMenuView(state: state))
        host.translatesAutoresizingMaskIntoConstraints = true
        container.addSubview(host)
        container.host = host
        panel.contentView = container
    }

    /// The card's size: as wide as its widest line on one line, at least 160 pt, and as tall as its lines.
    var cardSize: CGSize {
        let drawn = (container.host?.fittingSize.width ?? 0) - 2 * Self.shadowRoom
        let width = max(MenuModel.minimumWidth, minimumWidth.rounded(.up), drawn.rounded(.up))
        return CGSize(width: width, height: MenuModel.tops(entries).height)
    }

    /// Opens the menu for an anchor in screen points (y up): a … button's frame, or the pointer as a rectangle of no size.
    func show(anchor: CGRect, alignRight: Bool, over window: NSWindow) {
        LookMenu.shown?.close()
        guard !entries.isEmpty else { return }
        let size = cardSize
        // The screen the anchor is on, so a window across two displays gets its menu beside the pointer; the stage in `demo check`.
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: anchor.midX, y: anchor.midY)) }
        let visible = WindowStage.area ?? screen?.visibleFrame ?? WindowStage.visibleFrame(for: window) ?? window.frame
        let placed = MenuModel.place(size: size, anchor: anchor, alignRight: alignRight, visible: visible)
        state.visibleHeight = placed.frame.height
        state.width = placed.frame.width
        let room = Self.shadowRoom
        panel.setFrame(placed.frame.insetBy(dx: -room, dy: -room), display: false)
        container.host?.frame = container.bounds
        container.host?.autoresizingMask = [.width, .height]
        parent = window
        window.addChildWindow(panel, ordered: .above)
        panel.orderFront(nil)
        isOpen = true
        openedAt = Date()
        LookMenu.shown = self
        watch()
        NSAccessibility.post(element: container, notification: .created)
        // VoiceOver says that a menu opened and how many items it has; then each item as the keys reach it.
        let count = entries.compactMap(\.item).count
        NSAccessibility.post(element: container, notification: .announcementRequested,
                             userInfo: [.announcement: String(localized: "Menu, \(count) items"), .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// The card's frame in screen points.
    var cardFrame: CGRect { panel.frame.insetBy(dx: Self.shadowRoom, dy: Self.shadowRoom) }

    /// The line under a screen point, nil outside the card.
    func index(atScreen point: CGPoint) -> Int? {
        let card = cardFrame
        guard card.contains(point) else { return nil }
        return MenuModel.index(at: card.maxY - point.y + state.offset, in: entries)
    }

    var highlighted: Int? { state.highlighted }
    /// How far a long menu is scrolled; the panel it lives in. For `demo check`.
    var scrollOffset: CGFloat { state.offset }
    var window: NSWindow { panel }

    /// Marks a line, as the keys do: a pop-up menu's chosen one when it opens (#249).
    func mark(_ index: Int?) { move(index.flatMap { MenuModel.isChoosable(entries, $0) ? $0 : nil }) }

    /// Marks the line under the pointer, or none.
    func point(atScreen point: CGPoint) {
        let index = index(atScreen: point)
        let next = index.flatMap { MenuModel.isChoosable(entries, $0) ? $0 : nil }
        if next != state.highlighted { state.highlighted = next }
    }

    /// Runs a line's item and closes; a line that is off, a divider or a title does nothing and leaves it open (AC9).
    func choose(_ index: Int?) {
        guard let index, MenuModel.isChoosable(entries, index), let action = actions[index] else { return }
        close()
        // After the menu is gone, so what the item opens comes in front of no menu.
        DispatchQueue.main.async { action() }
    }

    /// A release at a screen point after a press opened it: runs the item only when the pointer moved there, so a press held
    /// where a long menu covers the pointer runs nothing.
    func release(atScreen point: CGPoint, moved: Bool) {
        if moved, let index = index(atScreen: point) { choose(index) }
    }

    /// A click in another app, or another app in front: the menu closes and runs nothing.
    private func anotherAppCameForward() { close() }

    /// Set by `demo check` around the one step that tries another app coming in front, so the real observer is what it tries.
    static var watchesOtherAppsOnStage = false

    func close() {
        guard isOpen else { return }
        isOpen = false
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        observers = []
        parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        if LookMenu.shown === self { LookMenu.shown = nil }
        didClose()
    }

    // MARK: - Keys, clicks outside, and leaving

    private func watch() {
        if let keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            let taken = MainActor.assumeIsolated { self?.key(event) == true }
            return taken ? nil : event
        }) { monitors.append(keys) }
        // A click anywhere else in Murmeli closes the menu and does nothing else, as on macOS's menus (AC7); one outside a window
        // (the menu bar icon) closes it and goes on. The wheel outside closes it too, so the row never scrolls away from it.
        if let clicks = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel], handler: {
            [weak self] event in
            let swallowed = MainActor.assumeIsolated { () -> Bool in
                guard let self, self.isOpen, event.window !== self.panel else { return false }
                self.close()
                return event.window != nil && event.type != .scrollWheel
            }
            return swallowed ? nil : event
        }) { monitors.append(clicks) }
        // A click in another app or another app coming in front closes it too: a menu opened over a window of Murmeli that
        // isn't in front must not stay over the app you went to. A global monitor of the mouse needs no permission. On
        // `demo check`'s stage (D-98) these are the clicks and apps of the person using the Mac meanwhile, not the check's:
        // there the check turns the watch on only for its one step (`watchesOtherAppsOnStage`).
        if WindowStage.area == nil || Self.watchesOtherAppsOnStage {
            if let elsewhere = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown], handler: {
                [weak self] _ in MainActor.assumeIsolated { self?.anotherAppCameForward() }
            }) { monitors.append(elsewhere) }
            let pid = ProcessInfo.processInfo.processIdentifier
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                                               object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                if app?.processIdentifier != pid { MainActor.assumeIsolated { self?.anotherAppCameForward() } }
            })
        }
        let center = NotificationCenter.default
        let close: @Sendable (Notification) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.close() } }
        observers.append(center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main, using: close))
        if let parent {
            for name in [NSWindow.willCloseNotification, NSWindow.didMoveNotification, NSWindow.didResizeNotification,
                         NSWindow.didMiniaturizeNotification] {
                observers.append(center.addObserver(forName: name, object: parent, queue: .main, using: close))
            }
            if parent.isKeyWindow {
                observers.append(center.addObserver(forName: NSWindow.didResignKeyNotification, object: parent, queue: .main, using: close))
            }
        }
    }

    /// The menu's keys (AC6); true when the menu took the key.
    func key(_ event: NSEvent) -> Bool {
        guard isOpen else { return false }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.numericPad, .function, .capsLock])
        switch event.keyCode {
        case 125: move(MenuModel.move(from: state.highlighted, forward: true, in: entries))
        case 126: move(MenuModel.move(from: state.highlighted, forward: false, in: entries))
        case 115: move(MenuModel.end(first: true, in: entries))
        case 119: move(MenuModel.end(first: false, in: entries))
        case 36, 76: choose(state.highlighted)
        case 53: close()
        case 49 where typed.isEmpty || Date().timeIntervalSince(typedAt) > 1: choose(state.highlighted)
        default:
            // Any other key with ⌘ or ⌃ closes the menu and goes on to the window, as macOS's menus pass it on.
            guard modifiers.isDisjoint(with: [.command, .control]), let characters = event.characters, !characters.isEmpty else {
                close()
                return false
            }
            // Left, Right, the function keys and other keys without a letter do nothing in the menu.
            if characters.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || (0xF700...0xF8FF).contains($0.value) }) {
                return true
            }
            if Date().timeIntervalSince(typedAt) > 1 { typed = "" }
            typed += characters
            typedAt = Date()
            move(MenuModel.match(typed, from: state.highlighted, in: entries))
        }
        return true
    }

    private func move(_ index: Int?) {
        state.highlighted = index
        guard let index else { return }
        // A long menu scrolls the line into view.
        let (tops, _) = MenuModel.tops(entries)
        let top = tops[index], bottom = top + MenuModel.height(of: entries[index])
        if top < state.offset + MenuModel.inset { state.offset = max(0, top - MenuModel.inset) }
        if bottom > state.offset + state.visibleHeight - MenuModel.inset {
            state.offset = bottom - state.visibleHeight + MenuModel.inset
        }
        container.focusAccessibility(on: index)
    }

    func scroll(by delta: CGFloat) {
        let most = max(0, MenuModel.tops(entries).height - state.visibleHeight)
        state.offset = min(max(0, state.offset - delta), most)
    }

    // MARK: - Press, drag and release

    /// A right-click or Control-click opened the menu: follows the pointer until the button is up, as macOS's context menus do
    /// (AC8). Released over an item after moving, it runs; released where it was pressed, the menu stays open.
    func track(from down: NSEvent, in window: NSWindow) {
        let start = window.convertPoint(toScreen: down.locationInWindow)
        let mask: NSEvent.EventTypeMask = down.type == .rightMouseDown ? [.rightMouseDragged, .rightMouseUp]
            : [.leftMouseDragged, .leftMouseUp]
        while isOpen, let event = window.nextEvent(matching: mask, until: Date().addingTimeInterval(60), inMode: .eventTracking,
                                                   dequeue: true) {
            let location = window.convertPoint(toScreen: event.locationInWindow)
            let moved = hypot(location.x - start.x, location.y - start.y) > 3
            // A release where it was pressed keeps the marked line: a pop-up's chosen one (#249).
            if moved { point(atScreen: location) }
            if event.type == .rightMouseUp || event.type == .leftMouseUp {
                release(atScreen: location, moved: moved)
                return
            }
        }
    }

    // MARK: - Accessibility

    /// The items as VoiceOver reads them, each with its frame in screen points (AC13).
    func accessibilityItems() -> [(index: Int, title: String, frame: CGRect)] {
        let (tops, _) = MenuModel.tops(entries)
        let card = cardFrame
        return entries.indices.compactMap { index in
            guard let item = entries[index].item else { return nil }
            let frame = CGRect(x: card.minX, y: card.maxY - (tops[index] - state.offset) - MenuModel.itemHeight,
                               width: card.width, height: MenuModel.itemHeight)
            return (index, item.title, frame)
        }
    }
}

/// What the drawing shows: the line marked, the scroll, the card's size.
@MainActor
final class LookMenuState: ObservableObject {
    let entries: [MenuModel.Entry]
    @Published var highlighted: Int?
    @Published var offset: CGFloat = 0
    var visibleHeight: CGFloat = 0
    var width: CGFloat = 0

    init(entries: [MenuModel.Entry]) { self.entries = entries }
}

/// The panel: never key or main, so the window under it keeps the keyboard and Murmeli is never activated.
private final class LookMenuPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .popUpMenu
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Takes every mouse event in the panel and maps it to a line with `MenuModel`, so what is drawn and what is clicked agree; it is
/// also the menu VoiceOver reads.
private final class LookMenuContainer: NSView {
    weak var menu_: LookMenu?
    weak var host: NSView?
    private var tracking: NSTrackingArea?
    private var elements: [Int: LookMenuElement] = [:]

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    private func screenPoint(_ event: NSEvent) -> CGPoint {
        window?.convertPoint(toScreen: event.locationInWindow) ?? .zero
    }

    override func mouseMoved(with event: NSEvent) { menu_?.point(atScreen: screenPoint(event)) }
    override func mouseDragged(with event: NSEvent) { menu_?.point(atScreen: screenPoint(event)) }
    override func rightMouseDragged(with event: NSEvent) { menu_?.point(atScreen: screenPoint(event)) }
    override func mouseExited(with event: NSEvent) { menu_?.point(atScreen: CGPoint(x: -.greatestFiniteMagnitude, y: 0)) }
    override func mouseDown(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { menu_?.choose(menu_?.index(atScreen: screenPoint(event))) }
    override func rightMouseUp(with event: NSEvent) { menu_?.choose(menu_?.index(atScreen: screenPoint(event))) }
    override func scrollWheel(with event: NSEvent) { menu_?.scroll(by: event.scrollingDeltaY) }

    // MARK: Accessibility

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .menu }

    override func accessibilityChildren() -> [Any]? {
        guard let menu_ else { return [] }
        return menu_.accessibilityItems().map { item in
            let element = elements[item.index] ?? LookMenuElement(menu: menu_, index: item.index, parent: self)
            elements[item.index] = element
            element.setAccessibilityLabel(item.title)
            element.setAccessibilityFrame(item.frame)
            return element
        }
    }

    func focusAccessibility(on index: Int) {
        _ = accessibilityChildren()
        for (number, element) in elements { element.setAccessibilityFocused(number == index) }
        guard let element = elements[index] else { return }
        NSAccessibility.post(element: element, notification: .focusedUIElementChanged)
        // Keyboard focus stays in the window under the menu, so the item is also said out loud.
        var words = [element.accessibilityLabel() ?? ""]
        if !element.isAccessibilityEnabled() { words.append(String(localized: "dimmed")) }
        NSAccessibility.post(element: self, notification: .announcementRequested,
                             userInfo: [.announcement: words.joined(separator: ", "), .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}

/// One item for VoiceOver: a menu item with its key, its checkmark and whether it is off, pressed like a click.
private final class LookMenuElement: NSAccessibilityElement {
    private weak var menu: LookMenu?
    private let index: Int

    init(menu: LookMenu, index: Int, parent: NSView) {
        self.menu = menu
        self.index = index
        super.init()
        setAccessibilityParent(parent)
        setAccessibilityRole(.menuItem)
        if let item = menu.entries[index].item {
            setAccessibilityEnabled(!item.isOff)
            if let key = item.key { setAccessibilityHelp(key) }
            if let checked = item.isChecked { setAccessibilityValue(checked ? 1 : 0) }
        }
    }

    override func accessibilityPerformPress() -> Bool {
        MainActor.assumeIsolated {
            guard let menu, MenuModel.isChoosable(menu.entries, index) else { return false }
            menu.choose(index)
            return true
        }
    }
}

/// A menu item's text: its color, kept readable on the marker (`DesignColor.onMarkedMenuItem`).
struct MenuText: ShapeStyle {
    let color: DesignColor
    let marked: Bool

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        guard marked else { return LookColor(color: color).resolve(in: environment) }
        let dark = environment.colorScheme == .dark
        let text = color.onMarkedMenuItem(dark: dark, increasedContrast: environment.increasedContrast,
                                          personal: environment.personalAccent?.color(dark: dark))
        return Color.Resolved(DesignColor.Value(text))
    }
}

/// The drawing: the card, its lines in `MenuModel`'s heights, the marked line on the light accent.
struct LookMenuView: View {
    @ObservedObject var state: LookMenuState

    private var hasChecks: Bool { state.entries.contains { $0.item?.isChecked != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(state.entries.indices, id: \.self) { index in
                line(index).frame(height: MenuModel.height(of: state.entries[index]))
            }
        }
        .padding(MenuModel.inset)
        // As wide as the card, so the marker spans it also where the card is wider than its lines (a pop-up's, #249).
        .frame(minWidth: max(MenuModel.minimumWidth, state.width), alignment: .leading)
        .fixedSize(horizontal: true, vertical: true)
        .offset(y: -state.offset)
        .frame(width: state.width > 0 ? state.width : nil, height: state.visibleHeight > 0 ? state.visibleHeight : nil,
               alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: DesignScale.groupRadius, style: .continuous))
        .background(.look(.surfaceRaised), in: RoundedRectangle(cornerRadius: DesignScale.groupRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DesignScale.groupRadius, style: .continuous).strokeBorder(.look(.separator)))
        // The Undo message's shadow (D-114).
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
        .padding(LookMenu.shadowRoom)
        .murmeliLook()
        .accessibilityHidden(true)
    }

    @ViewBuilder private func line(_ index: Int) -> some View {
        switch state.entries[index] {
        case .divider:
            Rectangle().fill(.look(.separator)).frame(height: 1).padding(.horizontal, 10).frame(maxHeight: .infinity)
        case .title(let title):
            Text(verbatim: title)
                .font(.system(size: DesignScale.caption, weight: .semibold))
                .foregroundStyle(.look(.textSecondary))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 4)
        case .item(let item):
            HStack(spacing: 6) {
                if hasChecks {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.look(.accent))
                        .opacity(item.isChecked == true ? 1 : 0)
                        .frame(width: 14)
                }
                Text(verbatim: item.title)
                    .font(.look(.body))
                    .foregroundStyle(MenuText(color: item.isDestructive ? .danger : .textPrimary, marked: state.highlighted == index))
                    .lineLimit(1)
                    .fixedSize()
                Spacer(minLength: 24)
                if let key = item.key {
                    Text(verbatim: key).font(.look(.body))
                        .foregroundStyle(MenuText(color: .textSecondary, marked: state.highlighted == index)).fixedSize()
                }
            }
            .padding(.horizontal, 10)
            .frame(maxHeight: .infinity)
            .background {
                if state.highlighted == index {
                    RoundedRectangle(cornerRadius: DesignScale.innerRadius, style: .continuous).fill(.look(.accentSoft))
                }
            }
            .opacity(item.isOff ? 0.45 : 1)
        }
    }
}
