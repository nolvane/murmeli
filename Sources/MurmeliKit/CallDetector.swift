import Foundation

/// When to offer recording a call (#226, D-119): an app that has had the microphone and sound running together for a few
/// seconds is probably in a call. A voice chat with an assistant looks the same, so the meeting reminder is offered, once,
/// only for a known meeting app or while a camera is on (#310, D-163). Pure: the app reads Core Audio every two seconds and
/// hands over which apps run input and output, the time, whether Murmeli is busy and whether a camera is on.
public struct CallDetector {
    public struct Activity: Equatable, Sendable {
        public var input: Bool
        public var output: Bool
        public init(input: Bool, output: Bool) {
            self.input = input
            self.output = output
        }
    }

    public enum Action: Equatable {
        /// Show the reminder with this app chosen.
        case offer(String)
        /// The offered app let go of the microphone: hide the reminder unless it was touched.
        case withdraw
    }

    /// How long input and output run together before the offer: a sound or a voice message is shorter.
    public static let settle: TimeInterval = 4
    /// Reads in a row without input before an app counts as having let go: a device change stops input for a moment.
    public static let quietReads = 2

    /// Murmeli itself, whose own microphone never counts.
    private let own: String?
    /// The apps offered without a camera (#310, D-163).
    private let meetingApps: Set<String>
    /// Since when each app has had input and output running together.
    public private(set) var since: [String: Date] = [:]
    /// Reads in a row without input, by app.
    private var quiet: [String: Int] = [:]
    /// Declined or recorded: not offered again until the app lets go of the microphone.
    private var held: Set<String> = []
    public private(set) var offered: String?

    public init(own: String?, meetingApps: Set<String> = MeetingApps.known) {
        self.own = own
        self.meetingApps = meetingApps
    }

    /// Whether the camera decides anything in this read: an app that isn't a known meeting app has both streams (#310, D-163).
    public static func needsCamera(_ apps: [String: Activity], own: String?, meetingApps: Set<String> = MeetingApps.known) -> Bool {
        apps.contains { $0.value.input && $0.value.output && $0.key != own && !meetingApps.contains($0.key) }
    }

    /// One read. `busy`: a meeting records, saves or shows its card, or a dictation, voice note or reading runs. `camera`: any
    /// camera of this Mac is in use, whichever app uses it. Apps are followed without it, so a camera switched on later
    /// brings the offer then, and Cancel holds a call from before that.
    public mutating func update(_ apps: [String: Activity], at now: Date, busy: Bool, camera: Bool) -> Action? {
        var action: Action?
        // An app is followed from its first read with input; one that only plays sound isn't.
        for app in Set(apps.filter(\.value.input).keys).union(since.keys).union(quiet.keys).union(held).union(offered.map { [$0] } ?? []) {
            let activity = apps[app] ?? Activity(input: false, output: false)
            if activity.input {
                quiet[app] = nil
            } else {
                let reads = (quiet[app] ?? 0) + 1
                quiet[app] = reads
                if reads >= Self.quietReads {
                    quiet[app] = nil
                    since[app] = nil
                    held.remove(app)
                    if offered == app {
                        offered = nil
                        action = .withdraw
                    }
                    continue
                }
            }
            if activity.input && activity.output, app != own {
                if since[app] == nil { since[app] = now }
            } else {
                since[app] = nil
            }
        }
        if action != nil || busy || offered != nil { return action }
        let ready = since.filter {
            (camera || meetingApps.contains($0.key)) && !held.contains($0.key) && now.timeIntervalSince($0.value) >= Self.settle
        }
        guard let app = ready.min(by: { ($0.value, $0.key) < ($1.value, $1.key) })?.key else { return nil }
        offered = app
        return .offer(app)
    }

    /// The reminder was answered, Cancel or Start recording: the calls going on now aren't offered again, each until its
    /// app lets go of the microphone.
    public mutating func answered() {
        held.formUnion(since.keys)
        if let offered { held.insert(offered) }
        offered = nil
    }

    /// Which running apps run input and output, from Core Audio's processes: a helper process counts for the app whose
    /// bundle ID it starts with, the longest match (`MeetingApps.belongs`); a process of no running app counts for none,
    /// so a call in Safari, played by WebKit's shared processes, is never noticed.
    public static func activity(of processes: [(bundleID: String, input: Bool, output: Bool)],
                                apps: [String]) -> [String: Activity] {
        var result: [String: Activity] = [:]
        for process in processes where process.input || process.output {
            guard let app = apps.filter({ MeetingApps.belongs(processBundleID: process.bundleID, to: $0) })
                .max(by: { $0.count < $1.count }) else { continue }
            var activity = result[app] ?? Activity(input: false, output: false)
            activity.input = activity.input || process.input
            activity.output = activity.output || process.output
            result[app] = activity
        }
        return result
    }

    /// WebKit's shared processes together, which count for no app: a call or a page in Safari (#311, D-164).
    public static func webActivity(of processes: [(bundleID: String, input: Bool, output: Bool)]) -> Activity {
        let web = processes.filter { MeetingApps.belongs(processBundleID: $0.bundleID, to: "com.apple.WebKit") }
        return Activity(input: web.contains(where: \.input), output: web.contains(where: \.output))
    }
}
