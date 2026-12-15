import AppKit
import MurmeliKit

/// The apps Add app offers in Settings → Rewriting (#215, D-112): the ones in the applications folders and those running now.
/// Read when the page shows, off the main thread (D-31), only names and bundle IDs; the page keeps the list while it is there.
struct InstalledApp: Hashable, Sendable {
    let bundleID: String
    let name: String
}

enum InstalledApps {
    static let folders = [
        URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: "/Applications/Utilities"),
        URL(fileURLWithPath: "/System/Applications"), URL(fileURLWithPath: "/System/Applications/Utilities"),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
    ]

    /// Apps that can get a rule (no password apps, not Murmeli), by name.
    @MainActor static func load() async -> [InstalledApp] {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
            .compactMap { app in app.bundleIdentifier.flatMap { id in app.localizedName.map { InstalledApp(bundleID: id, name: $0) } } }
        let own = Bundle.main.bundleIdentifier
        return await Task.detached(priority: .userInitiated) {
            var seen = Set<String>()
            return (folders.flatMap(apps(in:)) + running)
                .filter { AppTemplates.mayRewrite(bundleID: $0.bundleID, ownBundleID: own) && seen.insert($0.bundleID).inserted }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }.value
    }

    /// The apps directly in a folder, and one folder deeper, where some apps put themselves.
    nonisolated static func apps(in folder: URL) -> [InstalledApp] {
        let files = FileManager.default
        func list(_ url: URL) -> [URL] {
            (try? files.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
        }
        let first = list(folder)
        let deeper = first.filter { $0.pathExtension.isEmpty && $0.hasDirectoryPath && $0.lastPathComponent != "Utilities" }.flatMap(list)
        return (first + deeper).filter { $0.pathExtension == "app" }.compactMap { url in
            guard let id = Bundle(url: url)?.bundleIdentifier else { return nil }
            return InstalledApp(bundleID: id, name: name(at: url))
        }
    }

    /// The app's name in your language, as Finder shows it.
    nonisolated static func name(at url: URL) -> String {
        let shown = FileManager.default.displayName(atPath: url.path)
        return shown.hasSuffix(".app") ? (shown as NSString).deletingPathExtension : shown
    }
}
