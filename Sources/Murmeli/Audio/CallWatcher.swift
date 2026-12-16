import AppKit
import MurmeliKit

/// Notices a call (#226, D-119): every two seconds, while "Offer to record when a call starts" is on, it reads which apps'
/// processes run the microphone and sound (Core Audio's two flags per process, never the sound itself) and tells the
/// meeting reminder when to appear and when to go away. Which app is in a call stays in memory only while it uses the
/// microphone; nothing it reads is written, logged or sent.
@MainActor
final class CallWatcher {
    static let interval: TimeInterval = 2

    /// A meeting card or bar is shown, or Murmeli dictates, records a voice note or reads aloud.
    var isBusy: () -> Bool = { false }
    var offer: (String) -> Void = { _ in }
    var withdraw: () -> Void = {}

    private let own: String?
    /// False on `demo check`, which hands in stand-in reads.
    private let readsCoreAudio: Bool
    private var detector: CallDetector
    private var timer: Timer?
    private var reading = false
    private let queue = DispatchQueue(label: "Murmeli.CallWatcher", qos: .utility)

    init(own: String? = Bundle.main.bundleIdentifier, readsCoreAudio: Bool = true) {
        self.own = own
        self.readsCoreAudio = readsCoreAudio
        detector = CallDetector(own: own)
    }

    /// Reads only while on, and only from macOS 14.2 on, which tells the apps' processes apart.
    var isOn = false {
        didSet {
            guard isOn != oldValue else { return }
            // Turned off: an offered reminder nobody touched goes away too.
            if !isOn, detector.offered != nil { withdraw() }
            timer?.invalidate()
            timer = nil
            detector = CallDetector(own: own)
            guard isOn, readsCoreAudio, MeetingController.canNoticeCalls else { return }
            let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.read() }
            }
            timer.tolerance = 0.5
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    /// The reminder was answered, Cancel or Start recording: the calls going on now aren't offered again.
    func answered() {
        detector.answered()
    }

    /// One read's result, by app; `demo check` hands in stand-ins with their times.
    func take(_ apps: [String: CallDetector.Activity], at now: Date) {
        guard isOn else { return }
        switch detector.update(apps, at: now, busy: isBusy()) {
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
        queue.async { [weak self] in
            let activity = CallDetector.activity(of: AppAudioTap.activity(), apps: apps)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.reading = false
                    self.take(activity, at: Date())
                }
            }
        }
    }
}
