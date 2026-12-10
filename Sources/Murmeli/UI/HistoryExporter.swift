import AppKit
import MurmeliKit
import UniformTypeIdentifiers

/// "Export history…" (#113, D-55): every kept dictation into one Markdown file you choose. The file is a copy that
/// the history's retention and "Clear history" never touch.
@MainActor
enum HistoryExporter {
    /// Asks where to save, in front of the window you are in, then writes off the main thread.
    static func export(_ entries: [DictationHistory.Entry]) {
        guard !entries.isEmpty else { return }
        let panel = NSSavePanel()
        panel.title = String(localized: "Export history")
        panel.message = String(localized: "A copy that Murmeli does not delete when the history's time is up.")
        panel.nameFieldStringValue = HistoryExport.fileName(prefix: String(localized: "Murmeli history"), date: Date())
        panel.directoryURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.canCreateDirectories = true
        let save: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                do {
                    try await write(entries, to: url)
                } catch {
                    showFailure(error)
                }
            }
        }
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window, completionHandler: save)
        } else {
            panel.begin(completionHandler: save)
        }
    }

    /// Formats and writes off the main thread (D-31), readable only by you like the history file itself.
    static func write(_ entries: [DictationHistory.Entry], to url: URL) async throws {
        let title = String(localized: "Murmeli history")
        try await Task.detached {
            let text = HistoryExport.markdown(entries, title: title)
            try Data(text.utf8).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }.value
    }

    private static func showFailure(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "The history could not be exported")
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}
