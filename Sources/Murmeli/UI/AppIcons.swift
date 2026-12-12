import AppKit

/// Apps' icons by bundle identifier, for the history's rows (#162, D-85) and Settings → Rewriting. Each app is looked
/// up once; an app that isn't installed, or an entry without an identifier, gets the system's generic app icon, so
/// rows stay aligned.
@MainActor
enum AppIcons {
    /// Found icons, and `nil` for apps that aren't installed, so a long history doesn't ask again for every row.
    private static var cache: [String: NSImage?] = [:]

    /// The app's own icon, `nil` when the identifier is missing or no such app is installed.
    static func installedIcon(for bundleID: String?) -> NSImage? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        if let cached = cache[bundleID] { return cached }
        let icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            .map { NSWorkspace.shared.icon(forFile: $0.path) }
        cache[bundleID] = .some(icon)
        return icon
    }

    /// The app's icon, or the generic app icon in its place.
    static func icon(for bundleID: String?) -> NSImage {
        installedIcon(for: bundleID) ?? placeholder
    }

    static var placeholder: NSImage { NSWorkspace.shared.icon(for: .application) }
}
