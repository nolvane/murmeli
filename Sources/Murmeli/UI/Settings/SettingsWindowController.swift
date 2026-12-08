import AppKit
import SwiftUI

/// The settings window: panes switched from the toolbar, the window sized to each pane, titled after
/// the pane shown, and opening again on the pane you used last.
///
/// D-50: the window is never taller than the screen it is on. A pane that does not fit scrolls, and you can
/// drag the window shorter; that height then is the most any pane is shown at, until you drag it back up.
///
/// Switching crossfades the two panes while the window grows or shrinks in one movement. Each pane keeps
/// its own height and stays pinned to the top of the window, so nothing is laid out again or slides while
/// the window moves, and a second click during the animation takes over from where it is.
@MainActor
final class SettingsWindowController: NSObject, NSToolbarDelegate {

    enum Pane: String, CaseIterable {
        case general, dictation, statistics, languages, dictionary, rewriting, history, about

        var title: String {
            switch self {
            case .general: return String(localized: "General")
            case .dictation: return String(localized: "Dictation")
            case .statistics: return String(localized: "Statistics")
            case .languages: return String(localized: "Languages")
            case .dictionary: return String(localized: "Dictionary")
            case .rewriting: return String(localized: "Rewriting")
            case .history: return String(localized: "History")
            case .about: return String(localized: "About")
            }
        }

        var symbol: String {
            switch self {
            case .general: return "gearshape"
            case .dictation: return "mic"
            case .statistics: return "chart.bar"
            case .languages: return "globe"
            case .dictionary: return "character.book.closed"
            case .rewriting: return "wand.and.stars"
            case .history: return "clock.arrow.circlepath"
            case .about: return "info.circle"
            }
        }

        var toolbarIdentifier: NSToolbarItem.Identifier { NSToolbarItem.Identifier(rawValue) }
    }

    private(set) var window: NSWindow?
    private var container: PaneContainer?
    /// A smaller screen for `demo check` (D-50): the most the window's content may be, in points.
    static var heightLimitForChecks: CGFloat?
    private let defaults: UserDefaults
    private let makePane: (Pane) -> AnyView
    private static let lastPaneKey = "settings.lastPane"

    init(defaults: UserDefaults = .standard, makePane: @escaping (Pane) -> AnyView) {
        self.defaults = defaults
        self.makePane = makePane
    }

    func show(_ pane: Pane? = nil) {
        show(pane, activating: true)
    }

    /// `activating: false` is for `demo check`, which must not take the keyboard from the app you use (#44).
    func show(_ pane: Pane?, activating: Bool) {
        let opening = window == nil
        if opening { build() }
        if let pane { select(pane) }
        if activating {
            NSApp.activate(ignoringOtherApps: true)
            window?.makeKeyAndOrderFront(nil)
        }
        // macOS may decline to activate a background app; the window should still come to the front.
        if !activating || !NSApp.isActive { window?.orderFrontRegardless() }
        container?.refit()
        if opening { window?.center() }
    }

    /// D-19: allowing Accessibility in System Settings can leave the settings window on another desktop;
    /// bring it back while it is still open (a window the user closed stays closed). Also run by `demo check`.
    func accessibilityWasGranted() {
        if window?.isVisible == true { show() }
    }

    /// The order before the statistics pane, when the last pane was stored as its index.
    private static let paneOrderBeforeStatistics: [Pane] = [.general, .dictation, .languages, .dictionary, .history, .about]

    /// The pane you used last, stored by name. Older versions stored its index in the old order; that
    /// integer is still read so an update opens the same pane (`string(forKey:)` would turn it into "2").
    private var lastPane: Pane {
        switch defaults.object(forKey: Self.lastPaneKey) {
        case let name as String: return Pane(rawValue: name) ?? .general
        case let index as Int where Self.paneOrderBeforeStatistics.indices.contains(index):
            return Self.paneOrderBeforeStatistics[index]
        default: return .general
        }
    }

    private func build() {
        let container = PaneContainer(panes: Pane.allCases.map { pane in
            let hosting = NSHostingController(rootView: makePane(pane))
            hosting.sizingOptions = [.preferredContentSize]
            hosting.title = pane.title
            return hosting
        })
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 400),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.contentView = container.view
        window.delegate = container
        window.collectionBehavior.insert(.fullScreenNone)
        window.isReleasedWhenClosed = false
        // D-19: showing the window brings it to the desktop you are on instead of switching to its old one.
        window.collectionBehavior.insert(.moveToActiveSpace)

        let toolbar = NSToolbar(identifier: "MurmeliSettings")
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        window.toolbarStyle = .preference

        self.container = container
        self.window = window
        select(lastPane)
        window.center()
    }

    private func select(_ pane: Pane) {
        guard let window, let container, let index = Pane.allCases.firstIndex(of: pane) else { return }
        window.toolbar?.selectedItemIdentifier = pane.toolbarIdentifier
        window.title = pane.title
        defaults.set(pane.rawValue, forKey: Self.lastPaneKey)
        container.show(index, animated: window.isVisible)
    }

    @objc private func selectFromToolbar(_ sender: NSToolbarItem) {
        guard let pane = Pane(rawValue: sender.itemIdentifier.rawValue) else { return }
        select(pane)
    }

    // MARK: - NSToolbarDelegate

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace] + Pane.allCases.map(\.toolbarIdentifier) + [.flexibleSpace]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        Pane.allCases.map(\.toolbarIdentifier)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let pane = Pane(rawValue: itemIdentifier.rawValue) else { return nil }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.label = pane.title
        item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: pane.title)
        item.target = self
        item.action = #selector(selectFromToolbar(_:))
        return item
    }
}

/// Holds the panes, shows one at a time pinned to the top, and keeps the window as tall as that pane.
///
/// The window is resized frame by frame, paced by the display (`setFrame(_:display:animate:)` blocks until
/// it is done, so a second click would wait). A sleeping display gives no frames, so a timer takes over
/// when they stop and a switch always finishes. The crossfade runs on the same clock, so the panes and the
/// window always move together.
@MainActor
private final class PaneContainer: NSViewController, NSWindowDelegate {
    private let panes: [NSViewController]
    /// Each pane sits in its own scroll view, made when the pane is first shown (D-50).
    private var scrollers: [PaneScrollView?]
    private var currentIndex: Int?
    /// The height you dragged the window to, the most any pane is shown at; `nil` is as tall as it needs (D-50).
    private var chosenHeight: CGFloat?
    /// The shortest you can drag the window, unless the pane itself is shorter.
    private static let minimumHeight: CGFloat = 240

    private static let switchDuration = 0.25
    private static let resizeDuration = 0.2

    private struct Fade {
        var incoming: NSView
        var incomingFrom: CGFloat
        var outgoing: NSView?
        var outgoingFrom: CGFloat
    }

    private var link: CADisplayLink?
    private var fallback: Timer?
    private var lastFrame: CFTimeInterval = 0
    private var started: CFTimeInterval = 0
    private var duration = 0.0
    private var fromFrame = NSRect.zero
    private var toFrame = NSRect.zero
    private var fade: Fade?

    init(panes: [NSViewController]) {
        self.panes = panes
        self.scrollers = Array(repeating: nil, count: panes.count)
        super.init(nibName: nil, bundle: nil)
        panes.forEach(addChild)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func loadView() {
        view = TopDownView(frame: NSRect(x: 0, y: 0, width: 540, height: 400))
    }

    private var animates: Bool {
        view.window?.isVisible == true && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    func show(_ index: Int, animated: Bool) {
        guard index != currentIndex, let window = view.window else { return }
        let previous = currentIndex.map(scroller)
        currentIndex = index
        let incoming = scroller(index)
        // A field still being edited in the pane you leave keeps its value and gives up the keyboard.
        window.makeFirstResponder(nil)

        // A pane still fading out from an earlier click goes now; only the two of this switch stay.
        for case let other? in scrollers where other !== incoming && other !== previous && other.superview != nil {
            other.removeFromSuperview()
            other.alphaValue = 1
        }
        let wasShown = incoming.superview === view
        if !wasShown { view.addSubview(incoming) }
        let size = place(index, in: window)
        if !wasShown { incoming.scrollToTop() }
        let frame = Self.windowFrame(window, fitting: size)

        guard animated, animates else {
            stopAnimation()
            previous?.removeFromSuperview()
            previous?.alphaValue = 1
            incoming.alphaValue = 1
            window.setFrame(frame, display: true)
            return
        }
        fade = Fade(incoming: incoming, incomingFrom: wasShown ? incoming.alphaValue : 0,
                    outgoing: previous, outgoingFrom: previous?.alphaValue ?? 0)
        incoming.alphaValue = fade?.incomingFrom ?? 0
        animate(window, to: frame, duration: Self.switchDuration)
    }

    /// The pane's scroll view, made the first time the pane is shown.
    private func scroller(_ index: Int) -> PaneScrollView {
        if let scroller = scrollers[index] { return scroller }
        let scroller = PaneScrollView(pane: panes[index].view)
        scrollers[index] = scroller
        return scroller
    }

    /// Gives the pane its own size inside its scroll view, and the scroll view what fits: at most the
    /// height you chose and the screen allows. Returns the size the window's content gets.
    @discardableResult
    private func place(_ index: Int, in window: NSWindow) -> NSSize {
        let size = Self.size(of: panes[index])
        let shown = NSSize(width: size.width,
                           height: min(size.height, chosenHeight ?? size.height, Self.availableHeight(window)).rounded(.down))
        let scroller = scroller(index)
        scroller.documentView?.frame.size = size
        scroller.frame = NSRect(origin: .zero, size: shown)
        window.contentMinSize = NSSize(width: size.width, height: min(size.height, Self.minimumHeight))
        window.contentMaxSize = size
        return shown
    }

    /// Measures the pane shown again once the window is on screen: before that, SwiftUI gives a form some
    /// extra room at the top, so the first pane would sit too low in a window that is too tall.
    /// Also brings back a window that reaches past the bottom of its screen (D-50).
    func refit() {
        guard let index = currentIndex, let window = view.window, link == nil else { return }
        view.layoutSubtreeIfNeeded()
        let frame = Self.windowFrame(window, fitting: place(index, in: window))
        guard Self.differs(frame, window.frame) else { return }
        window.setFrame(frame, display: true)
    }

    /// A pane that grows or shrinks by itself, such as Languages when you add one.
    override func preferredContentSizeDidChange(for viewController: NSViewController) {
        super.preferredContentSizeDidChange(for: viewController)
        guard let index = currentIndex, viewController === panes[index], let window = view.window else { return }
        let frame = Self.windowFrame(window, fitting: place(index, in: window))
        guard Self.differs(frame, window.frame) else { return }
        guard animates else {
            window.setFrame(frame, display: true)
            return
        }
        // During a switch the switch goes on, now towards the new height.
        animate(window, to: frame, duration: link == nil ? Self.resizeDuration : Self.switchDuration)
    }

    // MARK: - NSWindowDelegate

    /// Dragging the window: the pane follows, and the height you leave it at is kept for the other panes.
    func windowDidResize(_ notification: Notification) {
        guard let window = view.window, window.inLiveResize, let index = currentIndex else { return }
        stopAnimation()
        let height = view.bounds.height
        let scroller = scroller(index)
        scroller.frame.size.height = height
        // Dragged back to the pane's full height: no limit any more.
        chosenHeight = height >= (scroller.documentView?.frame.height ?? 0) - 1 ? nil : height
    }

    /// Moved to another display, perhaps a smaller one.
    func windowDidChangeScreen(_ notification: Notification) {
        refit()
    }

    // MARK: - Animation

    /// Starts (or takes over) the animation from where everything is right now.
    private func animate(_ window: NSWindow, to frame: NSRect, duration: Double) {
        fromFrame = window.frame
        toFrame = frame
        started = CACurrentMediaTime()
        self.duration = duration
        if var fade {
            fade.incomingFrom = fade.incoming.alphaValue
            fade.outgoingFrom = fade.outgoing?.alphaValue ?? 0
            self.fade = fade
        }
        if link == nil {
            let link = view.displayLink(target: self, selector: #selector(displayFrame(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
            lastFrame = CACurrentMediaTime()
            let fallback = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, CACurrentMediaTime() - self.lastFrame > 0.05 else { return }
                    self.step()
                }
            }
            RunLoop.main.add(fallback, forMode: .common)
            self.fallback = fallback
        }
    }

    @objc private func displayFrame(_ link: CADisplayLink) {
        lastFrame = CACurrentMediaTime()
        step()
    }

    private func step() {
        guard let window = view.window else {
            finishAnimation()
            return
        }
        let progress = min(1, (CACurrentMediaTime() - started) / max(duration, 0.01))
        let eased = CGFloat(progress * progress * (3 - 2 * progress))
        let height = (fromFrame.height + (toFrame.height - fromFrame.height) * eased).rounded()
        let width = (fromFrame.width + (toFrame.width - fromFrame.width) * eased).rounded()
        window.setFrame(NSRect(x: toFrame.minX, y: toFrame.maxY - height, width: width, height: height), display: true)
        if let fade {
            fade.incoming.alphaValue = fade.incomingFrom + (1 - fade.incomingFrom) * eased
            fade.outgoing?.alphaValue = fade.outgoingFrom * (1 - eased)
        }
        if progress >= 1 { finishAnimation() }
    }

    private func finishAnimation() {
        stopAnimation()
        guard let fade else { return }
        self.fade = nil
        fade.incoming.alphaValue = 1
        if let outgoing = fade.outgoing, outgoing !== currentIndex.map(scroller) {
            outgoing.removeFromSuperview()
            outgoing.alphaValue = 1
        }
    }

    private func stopAnimation() {
        link?.invalidate()
        link = nil
        fallback?.invalidate()
        fallback = nil
    }

    /// The pane's own size, measured by SwiftUI (also for a pane that has not been shown yet).
    private static func size(of pane: NSViewController) -> NSSize {
        let unlimited = CGFloat.greatestFiniteMagnitude
        if let hosting = pane as? NSHostingController<AnyView> {
            let size = hosting.sizeThatFits(in: NSSize(width: unlimited, height: unlimited))
            if size.height >= 1, size.width >= 1 {
                return NSSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
            }
        }
        return pane.view.fittingSize
    }

    /// The window frame for content of this size, keeping the top edge where it is, unless that would
    /// put the window past the bottom or top of its screen (D-50).
    private static func windowFrame(_ window: NSWindow, fitting size: NSSize) -> NSRect {
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin.x = window.frame.minX
        frame.origin.y = window.frame.maxY - frame.height
        if let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
            if frame.minY < visible.minY { frame.origin.y = visible.minY }
            if frame.maxY > visible.maxY { frame.origin.y = visible.maxY - frame.height }
        }
        return frame
    }

    /// The tallest the window's content can be on the screen it is on.
    private static func availableHeight(_ window: NSWindow) -> CGFloat {
        let limit = SettingsWindowController.heightLimitForChecks ?? .greatestFiniteMagnitude
        guard let visible = (window.screen ?? NSScreen.main)?.visibleFrame else { return limit }
        return min(window.contentRect(forFrameRect: visible).height, limit)
    }

    private static func differs(_ a: NSRect, _ b: NSRect) -> Bool {
        abs(a.height - b.height) >= 1 || abs(a.minY - b.minY) >= 1 || abs(a.width - b.width) >= 1
    }
}

/// Holds one pane at its own size and scrolls it when the window is shorter (D-50). The pane is pinned to
/// the top, so it starts at its top and stays there while the window changes height.
final class PaneScrollView: NSScrollView {
    /// The pane at its own size.
    let pane: NSView

    init(pane: NSView) {
        self.pane = pane
        super.init(frame: .zero)
        let document = TopDownView(frame: pane.frame)
        pane.frame = document.bounds
        pane.autoresizingMask = [.width, .height]
        document.addSubview(pane)
        documentView = document
        drawsBackground = false
        hasVerticalScroller = true
        autohidesScrollers = true
        borderType = .noBorder
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Whether the pane is taller than what is shown, so it scrolls.
    var scrolls: Bool { (documentView?.frame.height ?? 0) > frame.height + 0.5 }
    var isAtTop: Bool { contentView.bounds.minY < 0.5 }

    func scrollToTop() {
        contentView.scroll(to: .zero)
        reflectScrolledClipView(contentView)
    }
}

/// Counts from the top, so a pane placed at the origin stays at the top while the window changes height.
private final class TopDownView: NSView {
    override var isFlipped: Bool { true }
}
