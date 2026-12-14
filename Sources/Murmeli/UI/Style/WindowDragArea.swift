import AppKit
import SwiftUI

/// The empty parts of a page's header and the sidebar's top, which move the window as its title bar does (#214, D-109): the
/// main window's content reaches its top edge, and the title bar over it is clear.
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Area() }
    func updateNSView(_ view: NSView, context: Context) {}

    final class Area: NSView {
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                Self.doubleClick(in: window, choice: UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick"))
            } else {
                window?.performDrag(with: event)
            }
        }

        /// What System Settings → Desktop & Dock says a double-click on a title bar does; macOS's own default is to zoom.
        static func doubleClick(in window: NSWindow?, choice: String?) {
            switch choice {
            case "None": break
            case "Minimize": window?.performMiniaturize(nil)
            default: window?.performZoom(nil)
            }
        }
    }
}
