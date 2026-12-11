import AppKit

/// Save and open panels in front of the window you are in, and the alerts after them (#113, #110).
@MainActor
enum FilePanels {
    /// Shows `panel` as a sheet on the key window, or on its own without one, and hands over the chosen file.
    static func begin(_ panel: NSSavePanel, then use: @escaping @MainActor (URL) -> Void) {
        let done: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated { use(url) }
        }
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window, completionHandler: done)
        } else {
            panel.begin(completionHandler: done)
        }
    }

    static func showAlert(_ title: String, _ message: String, style: NSAlert.Style = .warning) {
        let alert = NSAlert()
        alert.alertStyle = style
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }
}
