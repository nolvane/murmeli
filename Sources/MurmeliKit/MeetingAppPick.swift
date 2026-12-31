import Foundation

/// Which app a meeting opened from the menu records (#311, D-164), now that nobody picks it: an app in a call, else the app
/// that plays sound, else only the microphone. Pure: the app hands over one read of Core Audio's flags.
public enum MeetingAppPick {
    /// - Parameters:
    ///   - web: WebKit's shared processes together, which no app can be named for (a call or a page in Safari).
    ///   - front: the app in front, or the one before Murmeli when Murmeli is.
    ///   - since: since when apps have been in a call, as far as known; one not known comes last.
    ///   - own: Murmeli, which never counts.
    /// - Returns: the app's bundle ID; nil records only the microphone.
    public static func app(in apps: [String: CallDetector.Activity], web: CallDetector.Activity, front: String?,
                           since: [String: Date], own: String?) -> String? {
        let others = apps.filter { $0.key != own }
        let calls = others.filter { $0.value.input && $0.value.output }
        if let front, calls[front] != nil { return front }
        if !calls.isEmpty {
            return calls.keys.min { (since[$0] ?? .distantFuture, $0) < (since[$1] ?? .distantFuture, $1) }
        }
        // A call in Safari: its sound can't be recorded on its own (D-82), and another app's would be the wrong one.
        if web.input && web.output { return nil }
        let sounding = others.filter(\.value.output)
        if let front, sounding[front] != nil { return front }
        // Sound from Safari may be the meeting, so another app isn't the only one then.
        return sounding.count == 1 && !web.output ? sounding.keys.first : nil
    }
}
