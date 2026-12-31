import Foundation

/// Which audio processes belong to the app a meeting records (#112, D-82). A browser or a call app plays a call
/// from a helper process whose bundle ID starts with the app's, so those count too. Processes shared by every app
/// (WebKit's, which also play Safari's pages) never count: they would record other apps' sound.
public enum MeetingApps {
    public static func belongs(processBundleID process: String, to app: String) -> Bool {
        guard !app.isEmpty else { return false }
        return process == app || process.hasPrefix(app + ".")
    }

    /// Meeting apps, and work chat apps with meetings of their own, whose calls are offered also with the camera off (#310,
    /// D-163). Bundle IDs as their installers name them. Browsers, assistants, dictation apps and personal messengers stay
    /// out: there only a camera in use tells a meeting from a voice chat.
    public static let known: Set<String> = [
        "us.zoom.xos",
        "com.microsoft.teams2", "com.microsoft.teams",
        "Cisco-Systems.Spark", "com.webex.meetingmanager", "com.cisco.webexmeetingsapp",
        "com.tinyspeck.slackmacgap",
        "com.ringcentral.glip",
        "org.jitsi.jitsi-meet",
        "com.tencent.meeting",
        "com.electron.lark",
        "app.tuple.app",
    ]
}
