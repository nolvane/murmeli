import AppKit
import SwiftUI

/// A window that shows a SwiftUI view, created the first time it is shown and kept afterwards.
@MainActor
final class HostingWindowController<Content: View> {
    private var window: NSWindow?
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
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: makeView()))
            window.title = title
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.isReleasedWhenClosed = false
            window.setContentSize(size)
            window.contentMinSize = minimumSize
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
