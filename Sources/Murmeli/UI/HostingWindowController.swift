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
    /// activate the app (the setup assistant, #125, D-51). The history window keeps the plain behaviour.
    private let followsActiveSpace: Bool

    init(title: String, size: NSSize, minimumSize: NSSize, resizable: Bool = true, followsActiveSpace: Bool = false,
         makeView: @escaping () -> Content) {
        self.title = title
        self.size = size
        self.minimumSize = minimumSize
        self.resizable = resizable
        self.followsActiveSpace = followsActiveSpace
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
            let window = NSWindow(contentViewController: hosting)
            window.title = title
            window.styleMask = resizable ? [.titled, .closable, .miniaturizable, .resizable] : [.titled, .closable]
            if followsActiveSpace { window.collectionBehavior.insert(.moveToActiveSpace) }
            window.toolbarStyle = .unified
            window.isReleasedWhenClosed = false
            window.setContentSize(size)
            window.contentMinSize = minimumSize
            window.center()
            self.window = window
        }
        guard let window else { return }
        if followsActiveSpace {
            WindowFront.bring(window, activating: activating)
        } else if activating {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        } else {
            window.orderFrontRegardless()
        }
    }
}

/// D-19: shows a window in front, also when macOS declines to activate a background app, as happens after
/// allowing a permission in System Settings. Shared by the settings window and the setup assistant (D-51).
@MainActor
enum WindowFront {
    static func bring(_ window: NSWindow, activating: Bool) {
        if activating {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
        if !activating || !NSApp.isActive { window.orderFrontRegardless() }
    }
}
