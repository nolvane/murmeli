import Foundation

/// Which audio processes belong to the app a meeting records (#112, D-82). A browser or a call app plays a call
/// from a helper process whose bundle ID starts with the app's, so those count too. Processes shared by every app
/// (WebKit's, which also play Safari's pages) never count: they would record other apps' sound.
public enum MeetingApps {
    public static func belongs(processBundleID process: String, to app: String) -> Bool {
        guard !app.isEmpty else { return false }
        return process == app || process.hasPrefix(app + ".")
    }
}
