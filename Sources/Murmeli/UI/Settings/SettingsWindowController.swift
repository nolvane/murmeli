import AppKit
import SwiftUI

/// The settings window: panes switched from the toolbar, the window sized to each pane, titled after
/// the pane shown, and opening again on the pane you used last.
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
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.contentView = container.view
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
private final class PaneContainer: NSViewController {
    private let panes: [NSViewController]
    private var current: NSViewController?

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
        let pane = panes[index]
        guard pane !== current, let window = view.window else { return }
        let previous = current
        current = pane
        // A field still being edited in the pane you leave keeps its value and gives up the keyboard.
        window.makeFirstResponder(nil)

        // A pane still fading out from an earlier click goes now; only the two of this switch stay.
        for other in panes where other !== pane && other !== previous && other.view.superview != nil {
            other.view.removeFromSuperview()
            other.view.alphaValue = 1
        }
        let wasShown = pane.view.superview === view
        let size = Self.size(of: pane)
        if !wasShown { view.addSubview(pane.view) }
        pane.view.frame = NSRect(origin: .zero, size: size)
        let frame = Self.windowFrame(window, fitting: size)

        guard animated, animates else {
            stopAnimation()
            previous?.view.removeFromSuperview()
            previous?.view.alphaValue = 1
            pane.view.alphaValue = 1
            window.setFrame(frame, display: true)
            return
        }
        fade = Fade(incoming: pane.view, incomingFrom: wasShown ? pane.view.alphaValue : 0,
                    outgoing: previous?.view, outgoingFrom: previous?.view.alphaValue ?? 0)
        pane.view.alphaValue = fade?.incomingFrom ?? 0
        animate(window, to: frame, duration: Self.switchDuration)
    }

    /// Measures the pane shown again once the window is on screen: before that, SwiftUI gives a form some
    /// extra room at the top, so the first pane would sit too low in a window that is too tall.
    func refit() {
        guard let pane = current, let window = view.window, link == nil else { return }
        view.layoutSubtreeIfNeeded()
        let size = Self.size(of: pane)
        guard abs(size.height - pane.view.frame.height) >= 1 else { return }
        pane.view.frame.size = size
        window.setFrame(Self.windowFrame(window, fitting: size), display: true)
    }

    /// A pane that grows or shrinks by itself, such as Languages when you add one.
    override func preferredContentSizeDidChange(for viewController: NSViewController) {
        super.preferredContentSizeDidChange(for: viewController)
        guard viewController === current, let window = view.window else { return }
        let size = Self.size(of: viewController)
        guard abs(size.height - viewController.view.frame.height) >= 1 else { return }
        viewController.view.frame.size = size
        let frame = Self.windowFrame(window, fitting: size)
        guard animates else {
            window.setFrame(frame, display: true)
            return
        }
        // During a switch the switch goes on, now towards the new height.
        animate(window, to: frame, duration: link == nil ? Self.resizeDuration : Self.switchDuration)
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
        if let outgoing = fade.outgoing, outgoing !== current?.view {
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

    /// The window frame for content of this size, keeping the top edge where it is.
    private static func windowFrame(_ window: NSWindow, fitting size: NSSize) -> NSRect {
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin.x = window.frame.minX
        frame.origin.y = window.frame.maxY - frame.height
        return frame
    }
}

/// Counts from the top, so a pane placed at the origin stays at the top while the window changes height.
private final class TopDownView: NSView {
    override var isFlipped: Bool { true }
}
