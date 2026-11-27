import Foundation

/// Fresh settings for `demo` and `render-previews`, never yours.
///
/// A suite name that is a full path keeps the settings file at that path, so it lands in the temporary
/// folder instead of `~/Library/Preferences`. (Deleting a suite from `~/Library/Preferences` does not
/// stick: `cfprefsd` writes an empty file back after the process has gone.) The folder is removed when
/// Murmeli exits, and macOS clears the temporary folder anyway.
enum ThrowawayDefaults {
    private static var folders: [URL] = []

    static func make(prefix: String) -> UserDefaults {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if folders.isEmpty {
            atexit { ThrowawayDefaults.removeAll() }
        }
        folders.append(folder)
        return UserDefaults(suiteName: folder.appendingPathComponent("settings").path) ?? .standard
    }

    private static func removeAll() {
        for folder in folders {
            try? FileManager.default.removeItem(at: folder)
        }
    }
}
