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
        FilePanels.begin(panel) { url in
            Task { @MainActor in
                do {
                    try await write(entries, to: url)
                } catch {
                    FilePanels.showAlert(String(localized: "The history could not be exported"), error.localizedDescription)
                }
            }
        }
    }

    /// Formats and writes off the main thread (D-31), readable only by you like the history file itself.
    static func write(_ entries: [DictationHistory.Entry], to url: URL) async throws {
        let title = String(localized: "Murmeli history")
        try await Task.detached {
            let data = Data(HistoryExport.markdown(entries, title: title).utf8)
            // Created as 0600 beside the target, then moved in place, so the file is never readable by others.
            let temporary = url.deletingLastPathComponent()
                .appendingPathComponent(".murmeli-export-\(UUID().uuidString)")
            guard FileManager.default.createFile(atPath: temporary.path, contents: data,
                                                 attributes: [.posixPermissions: 0o600]) else {
                throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: url.path])
            }
            do {
                if FileManager.default.fileExists(atPath: url.path) {
                    // Replacing may keep the old file's permissions.
                    let replaced = try FileManager.default.replaceItemAt(url, withItemAt: temporary) ?? url
                    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: replaced.path)
                } else {
                    try FileManager.default.moveItem(at: temporary, to: url)
                }
            } catch {
                try? FileManager.default.removeItem(at: temporary)
                throw error
            }
        }.value
    }
}
