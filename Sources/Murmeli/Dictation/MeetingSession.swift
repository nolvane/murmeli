import AppKit
import Combine
import MurmeliKit

/// One stream of a meeting's sound, 16 kHz mono, drained while it runs (#112, D-82).
protocol MeetingAudioSource: AnyObject {
    func start() throws
    func stop()
    /// The samples since the last call.
    func drain() -> [Float]
    /// False while only exact silence arrived: what macOS sends an app without the system audio permission.
    var hasHeardSound: Bool { get }
}

/// Writes the meeting's Markdown file while it runs: created once in the notes folder without overwriting anything,
/// then replaced with the longer transcript as pieces come in (#112, D-82).
protocol MeetingFileWriting: Sendable {
    func create(_ text: String, title: String, date: Date) async throws -> URL
    func update(_ text: String, at url: URL) async throws
}

/// A meeting recording (#112, part 2, D-82): your microphone as "Me" and the meeting app's sound as "Others", cut at
/// pauses into pieces of at most 30 s, transcribed while the meeting runs and written to a Markdown file in the notes
/// folder, so Stop is quick and a crash loses at most the piece being transcribed. The sound stays in memory, a few
/// seconds at a time, and is never written; only the text is.
@MainActor
final class MeetingSession: ObservableObject {
    enum Phase: Equatable {
        case recording
        case paused
        /// Stopped: the last pieces are transcribed and the file is written.
        case finishing
        case finished(URL?)
        case failed(String)
    }

    /// Why a meeting stopped, said in the bar after it.
    enum StopReason: Equatable {
        case user, limit, screenLocked
    }

    enum Notice: Equatable, Hashable {
        /// Only your microphone is recorded, and why (no app chosen, an older macOS, the tap failed).
        case microphoneOnly(String)
        /// The meeting app quit: your microphone keeps recording.
        case appQuit(String)
        /// Nothing but silence from the app for a while: likely the system audio permission.
        case noAppSound(String)
        case stopped(StopReason)
    }

    @Published private(set) var phase: Phase = .recording
    /// Seconds recorded, pauses left out.
    @Published private(set) var elapsed: Double = 0
    /// 0...1, the louder of the two sources, for the waveform.
    @Published private(set) var level: Float = 0
    @Published private(set) var notices: [Notice] = []
    @Published private(set) var fileURL: URL?

    let appName: String?
    let started: Date
    private var transcript: MeetingTranscript
    private let microphone: MeetingAudioSource
    private var app: MeetingAudioSource?
    private let appBundleID: String?
    private let transcribe: ([Float]) async throws -> String
    private let writer: MeetingFileWriting
    private let names: [MeetingTranscript.Source: String]
    private let heading: String
    private let fileTitle: String
    private let maximumSeconds: Double
    private let silenceHintSeconds: Double
    private var cutters: [MeetingTranscript.Source: PieceCutter]
    /// Seconds already cut into pieces per source, so each piece knows when it started.
    private var cutSeconds: [MeetingTranscript.Source: Double] = [.me: 0, .others: 0]
    private var queue: [(MeetingTranscript.Source, Double, [Float])] = []
    private var transcribing = false
    private var writing: Task<Void, Never>?
    private var pendingWrite = false
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var stopReason: StopReason = .user
    private var finishWaiters: [CheckedContinuation<Void, Never>] = []

    init(appName: String?, appBundleID: String?, microphone: MeetingAudioSource, app: MeetingAudioSource?,
         microphoneOnlyReason: String? = nil, transcribe: @escaping ([Float]) async throws -> String,
         writer: MeetingFileWriting, names: [MeetingTranscript.Source: String], heading: String, fileTitle: String,
         started: Date = Date(), maximumSeconds: Double = MeetingTranscript.maximumSeconds,
         silenceHintSeconds: Double = 30) {
        self.fileTitle = fileTitle
        self.appName = appName
        self.appBundleID = appBundleID
        self.microphone = microphone
        self.app = app
        self.transcribe = transcribe
        self.writer = writer
        self.names = names
        self.heading = heading
        self.started = started
        self.maximumSeconds = maximumSeconds
        self.silenceHintSeconds = silenceHintSeconds
        transcript = MeetingTranscript(started: started, appName: app == nil ? nil : appName)
        let cutter = PieceCutter(pieceSeconds: MeetingTranscript.pieceSeconds, searchSeconds: MeetingTranscript.searchSeconds)
        cutters = [.me: cutter, .others: cutter]
        if let microphoneOnlyReason { notices.append(.microphoneOnly(microphoneOnlyReason)) }
    }

    /// Starts both sources. The microphone failing fails the meeting; the app's sound failing leaves the microphone.
    func start() throws {
        try microphone.start()
        if let app {
            do {
                try app.start()
            } catch {
                self.app = nil
                notices.append(.microphoneOnly(error.localizedDescription))
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        let center = NSWorkspace.shared.notificationCenter
        let lock: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.stop(.screenLocked) }
        }
        observers = [
            center.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main, using: lock),
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main, using: lock),
            center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let quit = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                MainActor.assumeIsolated { self?.appQuit(bundleID: quit) }
            },
        ]
        Log.app.info("Meeting started: \(self.app == nil ? "microphone only" : "microphone and app", privacy: .public)")
    }

    var isActive: Bool { phase == .recording || phase == .paused }

    func pause() {
        guard phase == .recording else { return }
        take()
        phase = .paused
    }

    func resume() {
        guard phase == .paused else { return }
        // What came in while paused is dropped, so the clock and the transcript skip the pause.
        _ = microphone.drain()
        _ = app?.drain()
        phase = .recording
    }

    /// Stops recording; the last pieces are transcribed and the file is written in the background.
    func stop(_ reason: StopReason = .user) {
        guard isActive else { return }
        if phase == .recording { take() }
        stopReason = reason
        phase = .finishing
        timer?.invalidate()
        timer = nil
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.forEach { DistributedNotificationCenter.default().removeObserver($0) }
        observers = []
        microphone.stop()
        app?.stop()
        for source in MeetingTranscript.Source.allCases {
            if let rest = cutters[source]?.finish() { enqueue(source, rest) }
        }
        if reason != .user { notices.append(.stopped(reason)) }
        Log.app.info("Meeting stopped after \(Int(self.elapsed), privacy: .public) s")
        transcribeNext()
    }

    /// Waits until the file is written after Stop.
    func finished() async {
        if case .finished = phase { return }
        if case .failed = phase { return }
        await withCheckedContinuation { finishWaiters.append($0) }
    }

    // MARK: - While recording

    private func tick() {
        guard phase == .recording else { return }
        take()
        if elapsed >= maximumSeconds { stop(.limit) }
    }

    /// Takes what the sources captured into the cutters and queues the pieces that are complete.
    private func take() {
        let mine = microphone.drain()
        let theirs = app?.drain() ?? []
        elapsed += Double(mine.count) / 16_000
        level = max(Self.level(mine), Self.level(theirs))
        for piece in cutters[.me, default: PieceCutter()].add(mine) { enqueue(.me, piece) }
        if app != nil {
            for piece in cutters[.others, default: PieceCutter()].add(theirs) { enqueue(.others, piece) }
            if let app, !app.hasHeardSound, elapsed >= silenceHintSeconds,
               !notices.contains(where: { if case .noAppSound = $0 { true } else { false } }) {
                notices.append(.noAppSound(appName ?? ""))
            }
        }
    }

    private func enqueue(_ source: MeetingTranscript.Source, _ samples: [Float]) {
        let start = (cutSeconds[source] ?? 0)
        cutSeconds[source, default: 0] += Double(samples.count) / 16_000
        // A piece of silence is not transcribed: the model would only guess at it.
        guard Self.level(samples) > 0.02 else { return }
        queue.append((source, start, samples))
        transcribeNext()
    }

    private func transcribeNext() {
        guard !transcribing else { return }
        guard !queue.isEmpty else {
            if phase == .finishing { finish() }
            return
        }
        let (source, start, samples) = queue.removeFirst()
        transcribing = true
        Task { @MainActor in
            do {
                let text = try await transcribe(FileTranscription.padded(samples))
                transcript.add(.init(source: source, start: start, text: text))
                write()
            } catch {
                Log.app.error("Meeting piece failed: \(error.localizedDescription, privacy: .public)")
            }
            transcribing = false
            transcribeNext()
        }
    }

    func appQuit(bundleID: String?) {
        guard isActive, let bundleID, bundleID == appBundleID, let app else { return }
        if phase == .recording { take() }
        app.stop()
        if let rest = cutters[.others]?.finish() { enqueue(.others, rest) }
        self.app = nil
        notices.append(.appQuit(appName ?? ""))
    }

    // MARK: - The file

    private var markdown: String { transcript.markdown(names: names, heading: heading) }

    /// Writes the file now, or right after the write under way; never two at once, always the newest text.
    private func write() {
        guard writing == nil else {
            pendingWrite = true
            return
        }
        guard !transcript.isEmpty else { return }
        let text = markdown
        let url = fileURL
        let title = fileTitle
        let started = started
        let writer = writer
        writing = Task { @MainActor in
            do {
                if let url {
                    try await writer.update(text, at: url)
                } else {
                    fileURL = try await writer.create(text, title: title, date: started)
                }
                lastWritten = text
            } catch {
                Log.app.error("Meeting file not written: \(error.localizedDescription, privacy: .public)")
                if phase == .finishing {
                    writeFailed = true
                    writing = nil
                    phase = .failed(String(localized: "The meeting's transcript could not be saved in the notes folder."))
                    finishWaiters.forEach { $0.resume() }
                    finishWaiters = []
                    return
                }
            }
            writing = nil
            if pendingWrite {
                pendingWrite = false
                write()
            } else if phase == .finishing, !transcribing, queue.isEmpty {
                finish()
            }
        }
    }

    private func finish() {
        guard phase == .finishing else { return }
        // A write under way calls this again when it ends.
        if writing != nil || pendingWrite { return }
        if !transcript.isEmpty, lastWritten != markdown, !writeFailed {
            write()
            return
        }
        phase = .finished(fileURL)
        finishWaiters.forEach { $0.resume() }
        finishWaiters = []
    }

    private var lastWritten: String?
    private var writeFailed = false

    private static func level(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Float = 0
        for sample in samples { sum += sample * sample }
        let rms = (sum / Float(samples.count)).squareRoot()
        return min(max((20 * log10(max(rms, 1e-7)) + 55) / 43, 0), 1)
    }
}
