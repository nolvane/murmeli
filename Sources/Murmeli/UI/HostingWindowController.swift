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

    init(title: String, size: NSSize, minimumSize: NSSize, makeView: @escaping () -> Content) {
        self.title = title
        self.size = size
        self.minimumSize = minimumSize
        self.makeView = makeView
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
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.toolbarStyle = .unified
            window.isReleasedWhenClosed = false
            window.setContentSize(size)
            window.contentMinSize = minimumSize
            window.center()
            self.window = window
        }
        if activating {
            NSApp.activate(ignoringOtherApps: true)
            window?.makeKeyAndOrderFront(nil)
        } else {
            window?.orderFrontRegardless()
        }
    }
}
