import AppKit
import SwiftUI

/// A window that shows a SwiftUI view, created the first time it is shown and kept afterwards.
@MainActor
final class HostingWindowController<Content: View> {
    private(set) var window: NSWindow?
    private let title: String
    private let size: NSSize
    private let minimumSize: NSSize
    private let makeView: () -> Content
    private let resizable: Bool
    /// D-19: the window comes to the desktop you are on and to the front even when macOS declines to
    /// activate the app (the setup assistant, #125, D-51, and the main window, #118, D-54).
    private let followsActiveSpace: Bool
    /// The content reaches under the toolbar, as a sidebar needs (the main window, #118, D-54).
    private let fullSizeContent: Bool
    /// Puts an empty toolbar back when SwiftUI removes the window's toolbar (#184).
    private var toolbarKeeper: NSKeyValueObservation?
    /// The settings page the window shows, for the mouse wheel (#181, D-90); nil while it shows something else.
    var shownPage: () -> PaneScrollView? = { nil } {
        didSet { (window as? PagedWindow)?.shownPage = shownPage }
    }
    /// Asked before the window closes; false keeps it open (an unsaved note, #147).
    var shouldClose: () -> Bool = { true } {
        didSet { closeGuard.shouldClose = shouldClose }
    }
    private let closeGuard = CloseGuard()
    /// Called each time the window is shown, after it is set up (the main window's title, #197).
    var didShow: (NSWindow) -> Void = { _ in }
    /// Offers the sidebar's tracking separator to the toolbar put back for sections without toolbar items, so the
    /// title stays right of the sidebar instead of over it (#197, D-101).
    private let keptToolbar = KeptToolbarDelegate()

    init(title: String, size: NSSize, minimumSize: NSSize, resizable: Bool = true, followsActiveSpace: Bool = false,
         fullSizeContent: Bool = false, makeView: @escaping () -> Content) {
        self.title = title
        self.size = size
        self.minimumSize = minimumSize
        self.resizable = resizable
        self.followsActiveSpace = followsActiveSpace
        self.fullSizeContent = fullSizeContent
        self.makeView = makeView
    }

    var isOpen: Bool { window?.isVisible == true }

    /// D-19: brings the window back after a permission was allowed in System Settings, only while it is open
    /// (a window the user closed stays closed).
    func bringBackIfOpen() {
        if isOpen { show() }
    }

    func close() {
        window?.close()
    }

    func show() {
        show(activating: true)
    }

    /// `activating: false` is for `demo check`, which must not take the keyboard from the app you use (#44).
    func show(activating: Bool) {
        if window == nil {
            let hosting = NSHostingController(rootView: makeView())
            // Toolbar items and the search field declared in SwiftUI go into the window's toolbar.
            hosting.sceneBridgingOptions = [.toolbars]
            let window = PagedWindow(contentViewController: hosting)
            window.shownPage = shownPage
            window.title = title
            window.styleMask = resizable ? [.titled, .closable, .miniaturizable, .resizable] : [.titled, .closable]
            if fullSizeContent {
                window.styleMask.insert(.fullSizeContentView)
                // A toolbar in every section, also one without buttons, so the content never jumps up. SwiftUI's
                // toolbar bridging takes the toolbar away in a section without toolbar items (Dictionary); one
                // with only the sidebar's separator goes back in its place, so the title, the window buttons and the
                // sidebar stay where they are (#184, D-91).
                let identifier = "\(title).toolbar"
                let kept = keptToolbar
                if window.toolbar == nil { window.toolbar = kept.toolbar(identifier) }
                toolbarKeeper = window.observe(\.toolbar, options: [.new]) { window, _ in
                    DispatchQueue.main.async {
                        guard window.toolbar == nil else { return }
                        window.toolbar = kept.toolbar(identifier)
                        ToolbarKeeper.restores += 1
                    }
                }
            }
            if followsActiveSpace { window.collectionBehavior.insert(.moveToActiveSpace) }
            window.toolbarStyle = .unified
            window.isReleasedWhenClosed = false
            window.delegate = closeGuard
            window.setContentSize(size)
            window.contentMinSize = minimumSize
            WindowStage.center(window)
            self.window = window
        }
        guard let window else { return }
        (window as? PagedWindow)?.isClosed = false
        // A minimized window comes back, as a click on the Dock icon expects (#149).
        if window.isMiniaturized { window.deminiaturize(nil) }
        didShow(window)
        Self.fit(window)
        AppPresence.shared?.shown(window)
        if followsActiveSpace {
            WindowFront.bring(window, activating: activating)
        } else if activating {
            WindowStage.activate()
            window.makeKeyAndOrderFront(nil)
        } else {
            window.orderFrontRegardless()
        }
    }
}

extension HostingWindowController {
    /// D-50: a window is never taller or wider than the screen it is on; it moves inside the screen's visible part.
    static func fit(_ window: NSWindow) {
        guard let visible = WindowStage.visibleFrame(for: window) else { return }
        var frame = window.frame
        frame.size.width = min(frame.width, visible.width)
        frame.size.height = min(frame.height, visible.height)
        frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
        frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
        if frame != window.frame { window.setFrame(frame, display: true) }
    }
}

/// D-19: shows a window in front, also when macOS declines to activate a background app, as happens after
/// allowing a permission in System Settings. Shared by the settings window and the setup assistant (D-51).
@MainActor
enum WindowFront {
    static func bring(_ window: NSWindow, activating: Bool) {
        if activating {
            WindowStage.activate()
            window.makeKeyAndOrderFront(nil)
        }
        if !activating || !NSApp.isActive { window.orderFrontRegardless() }
    }
}

/// Where windows go and how the app is activated (#190, D-98). In the app: on the window's screen, and activating for
/// real. In `demo check`: a stage the size of the main screen's visible part beyond the right edge of every display, and
/// an activation that is only counted, so the check is never seen and never takes the keyboard.
@MainActor
enum WindowStage {
    /// The stage, set only by `demo check`.
    static var area: CGRect?
    /// How often the app was asked to activate while a stage is set.
    static var activationsAsked = 0

    /// A stage beyond the right edge of every display, as large as the main screen's visible part.
    static func offscreen() -> CGRect {
        let all = NSScreen.screens.reduce(CGRect.null) { $0.union($1.frame) }
        let size = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1440, height: 900)
        return CGRect(x: (all.isNull ? 0 : all.maxX) + 400, y: all.isNull ? 0 : all.minY, width: size.width, height: size.height)
    }

    static func activate() {
        if area != nil {
            activationsAsked += 1
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// The part of the screen a window must fit in (D-50).
    static func visibleFrame(for window: NSWindow) -> CGRect? {
        area ?? (window.screen ?? NSScreen.main)?.visibleFrame
    }

    static func center(_ window: NSWindow) {
        guard let area else { window.center(); return }
        window.setFrameOrigin(NSPoint(x: area.midX - window.frame.width / 2, y: area.midY - window.frame.height / 2))
    }

    /// A point on the stage for windows placed by hand, `offset` from its top left.
    static func origin(_ offset: CGPoint, height: CGFloat) -> CGPoint? {
        guard let area else { return nil }
        return CGPoint(x: area.minX + offset.x, y: area.maxY - offset.y - height)
    }
}

/// The window's delegate, only to ask before it closes.
private final class CloseGuard: NSObject, NSWindowDelegate {
    var shouldClose: () -> Bool = { true }

    func windowShouldClose(_ sender: NSWindow) -> Bool { shouldClose() }
}

/// How often an empty toolbar went back into a window, for `demo check` (#184): a few per section switch, never a loop.
@MainActor
enum ToolbarKeeper {
    static var restores = 0
}

/// The toolbar put back by the toolbar keeper (D-91): only the sidebar's tracking separator, so the window title sits
/// right of the sidebar as in the sections with toolbar items (#197, D-101).
@MainActor
final class KeptToolbarDelegate: NSObject, NSToolbarDelegate {
    func toolbar(_ identifier: String) -> NSToolbar {
        let toolbar = NSToolbar(identifier: identifier)
        toolbar.delegate = self
        return toolbar
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.sidebarTrackingSeparator] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.sidebarTrackingSeparator] }
    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? { nil }
}
