import AppKit
import MurmeliKit

/// Notices a call (#226, D-119): every two seconds, while "Offer to record when a call starts" is on, it reads which apps'
/// processes run the microphone and sound (Core Audio's two flags per process, never the sound itself) and, when an app that
/// isn't a known meeting app has both, whether a camera is in use (#310, D-163), and tells the meeting reminder when to
/// appear and when to go away. While a meeting records an app with "Stop recording when the
/// call ends" on, it reads the same way whatever the offer switch says, and hands that app's two flags to the meeting
/// (#264, D-135). Which app is in a call stays in memory only while it uses the microphone; nothing it reads is
/// written, logged or sent.
@MainActor
final class CallWatcher {
    static let interval: TimeInterval = 2

    /// A meeting card or bar is shown, or Murmeli dictates, records a voice note or reads aloud.
    var isBusy: () -> Bool = { false }
    var offer: (String) -> Void = { _ in }
    var withdraw: () -> Void = {}
    /// The recorded app's flags for the meeting, nil when the read failed (#264, D-135).
    var onMeetingActivity: (CallDetector.Activity?) -> Void = { _ in }

    private let own: String?
    private let meetingApps: Set<String>
    /// False on `demo check`, which hands in stand-in reads.
    private let readsCoreAudio: Bool
    private var detector: CallDetector
    private var timer: Timer?
    private var reading = false
    private let queue = DispatchQueue(label: "Murmeli.CallWatcher", qos: .utility)

    init(own: String? = Bundle.main.bundleIdentifier, meetingApps: Set<String> = MeetingApps.known,
         readsCoreAudio: Bool = true) {
        self.own = own
        self.meetingApps = meetingApps
        self.readsCoreAudio = readsCoreAudio
        detector = CallDetector(own: own, meetingApps: meetingApps)
    }

    /// Reads only while on, and only from macOS 14.2 on, which tells the apps' processes apart.
    var isOn = false {
        didSet {
            guard isOn != oldValue else { return }
            // Turned off: an offered reminder nobody touched goes away too.
            if !isOn, detector.offered != nil { withdraw() }
            detector = CallDetector(own: own, meetingApps: meetingApps)
            updateTimer()
        }
    }

    /// The app a meeting records, followed whatever `isOn` says (#264, D-135). Changing it keeps the offer's state, so a
    /// call still running after its meeting stopped is not offered again (AC13).
    var meetingApp: String? {
        didSet {
            guard meetingApp != oldValue else { return }
            updateTimer()
        }
    }

    /// Reads while either needs it, and only from macOS 14.2 on.
    private func updateTimer() {
        let reads = (isOn || meetingApp != nil) && readsCoreAudio && MeetingController.canNoticeCalls
        if !reads {
            timer?.invalidate()
            timer = nil
        } else if timer == nil {
            let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.read() }
            }
            timer.tolerance = 0.5
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    /// One read for the meeting: the recorded app's flags, an app missing from the read having neither; nil for a failed
    /// read. `demo check` hands in stand-ins.
    func takeForMeeting(_ apps: [String: CallDetector.Activity]?) {
        guard let meetingApp else { return }
        onMeetingActivity(apps.map { $0[meetingApp] ?? CallDetector.Activity(input: false, output: false) })
    }

    /// The reminder was answered, Cancel or Start recording: the calls going on now aren't offered again.
    func answered() {
        detector.answered()
    }

    /// One read's result, by app; `demo check` hands in stand-ins with their times.
    func take(_ apps: [String: CallDetector.Activity], at now: Date, camera: Bool) {
        guard isOn else { return }
        switch detector.update(apps, at: now, busy: isBusy(), camera: camera) {
        case .offer(let app): offer(app)
        case .withdraw: withdraw()
        case nil: break
        }
    }

    /// Core Audio is asked off the main thread, which it may hold for a moment (D-31).
    private func read() {
        guard !reading else { return }
        reading = true
        let apps = NSWorkspace.shared.runningApplications.compactMap { app in
            app.activationPolicy == .regular ? app.bundleIdentifier : nil
        }
        // The camera is asked only when it can bring an offer (#310, D-163).
        let offers = isOn && !isBusy()
        queue.async { [weak self, own, meetingApps] in
            // An empty list is a failed read (Core Audio restarting on a device change): Murmeli's own microphone alone
            // makes it non-empty while a meeting records, so it counts as not known, never as the call having ended.
            let processes = AppAudioTap.activity()
            let activity = processes.isEmpty ? nil : CallDetector.activity(of: processes, apps: apps)
            let camera = offers && CallDetector.needsCamera(activity ?? [:], own: own, meetingApps: meetingApps)
                && CameraUse.isAnyRunning()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.reading = false
                    if let activity { self.take(activity, at: Date(), camera: camera) }
                    self.takeForMeeting(activity)
                }
            }
        }
    }
}
