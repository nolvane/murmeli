import Foundation

/// Which audio processes belong to the app a meeting records (#112, D-82). A browser or a call app plays a call
/// from a helper process with its own bundle ID, so the helpers count too.
public enum MeetingApps {
    /// Safari's pages play through WebKit's shared processes, which carry WebKit's bundle IDs, not Safari's.
    static let sharedHelpers: [String: [String]] = [
        "com.apple.Safari": ["com.apple.WebKit."],
    ]

    public static func belongs(processBundleID process: String, to app: String) -> Bool {
        guard !app.isEmpty else { return false }
        if process == app || process.hasPrefix(app + ".") { return true }
        return sharedHelpers[app, default: []].contains { process.hasPrefix($0) }
    }
}
