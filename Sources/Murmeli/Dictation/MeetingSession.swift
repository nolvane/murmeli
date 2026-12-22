import AppKit
import Combine
import MurmeliKit

/// One stream of a meeting's sound, 16 kHz mono, drained while it runs (#112, D-82).
protocol MeetingAudioSource: AnyObject {
    func start() throws
    /// Stops capturing; what was captured stays for the next drain.
    func stop()
    /// The samples since the last call.
    func drain() -> [Float]
    /// False while only exact silence arrived: what macOS sends an app without the system audio permission.
    var hasHeardSound: Bool { get }
    /// Every few seconds while recording: picks up processes the app started since (a browser's new audio helper) and starts
    /// a source again that went away.
    func refresh()
    /// Should record but can't right now (#281, D-143).
    var isDown: Bool { get }
    /// The input's channels and whether echo cancellation is on, for the meeting's log line (#262, D-133).
    var inputChannels: Int { get }
    var cancelsEcho: Bool { get }
    /// The microphone's level per buffer, on the main thread (#274); a no-op for other sources.
    func onLevel(_ handler: ((Float) -> Void)?)
    /// The level of the last sound captured (#274), read from the main thread; 0 for a source that doesn't tell.
    var latestLevel: Float { get }
}

extension MeetingAudioSource {
    func onLevel(_ handler: ((Float) -> Void)?) {}
    var latestLevel: Float { 0 }
    func refresh() {}
    var isDown: Bool { false }
    var inputChannels: Int { 0 }
    var cancelsEcho: Bool { false }
}

/// Writes the meeting's Markdown file while it runs: created once in the notes folder without overwriting anything,
/// then replaced with the longer transcript as pieces come in (#112, D-82).
protocol MeetingFileWriting: Sendable {
    func create(_ text: String, title: String, date: Date) async throws -> URL
    func update(_ text: String, at url: URL) async throws
}

/// A meeting recording (#112, part 2, D-82): your microphone as "Me" and the meeting app's sound as "Others", cut at
/// pauses into pieces of at most 30 s, transcribed while the meeting runs and written to a Markdown file in the notes
/// folder, so Stop is quick and a crash loses at most the pieces not transcribed yet. The sound stays in memory, at
/// most about half a minute per source while the model keeps up, and is never written; only the text is.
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
        /// The call ended in the recorded app, or nobody answered "Stop recording?", or the app quit (#264, D-135).
        case callEnded, unanswered, appQuit
    }

    enum Notice: Equatable, Hashable {
        /// Only your microphone is recorded, and why (no app chosen, an older macOS, the tap failed).
        case microphoneOnly(String)
        /// The meeting app quit: your microphone keeps recording.
        case appQuit(String)
        /// Nothing but silence from the app for a while: likely the system audio permission.
        case noAppSound(String)
        /// Nothing but silence from the microphone for a while (#262, D-133).
        case noMicrophoneSound
        /// The microphone went away, or the app's sound can't be recorded right now; Murmeli keeps trying (#281, D-143).
        case microphoneDown
        case appSoundDown(String)
        /// Resume found no microphone: the meeting stays paused, and why.
        case notResumed(String)
        /// A piece could not be transcribed; the rest goes on.
        case piecesFailed
        /// The file could not be written yet; Murmeli keeps trying with every piece.
        case notSaved
        /// The others couldn't be told apart; the transcript keeps "Others".
        case speakersFailed
        /// The names could not be written: the file changed since, or the write failed.
        case namesNotSaved
        case stopped(StopReason)
        /// The recorded app quit, so the meeting stopped (#264, D-135).
        case appQuitStopped(String)
        /// "Stop recording?" with Stop and Keep recording (#264, D-135).
        case askStop(MeetingEnd.Ask)
    }

    @Published private(set) var phase: Phase = .recording {
        didSet { keepsDisplayOn(phase == .recording) }
    }
    /// Keeps the display on while the meeting records, so it isn't ended by the lock that follows (#289, D-151); a pause and
    /// every end let it sleep again. A stand-in on `demo check`.
    var keepsDisplayOn: (Bool) -> Void = { DisplayAwake.shared.set($0) }
    /// After each write of the file, with its place (#240): the Meetings page reads the folder again.
    var onWrite: ((URL) -> Void)?
    /// Seconds recorded, pauses left out, by the clock.
    @Published private(set) var elapsed: Double = 0
    /// The louder of the two sources, at the microphone's pace (about 47 times a second), for the meeting bar's wave
    /// (#274). Not published: the wave redraws itself and reads it, the bar doesn't.
    let meter = LevelMeter()
    @Published private(set) var notices: [Notice] = []
    @Published private(set) var fileURL: URL?
    /// Why a meeting ended without a transcript, said in the bar (#262, D-133).
    @Published private(set) var emptyReason: MeetingEmptyReason = .nothingSaid

    let appName: String?
    let started: Date
    private var transcript: MeetingTranscript
    private let microphone: MeetingAudioSource
    private var app: MeetingAudioSource?
    /// The app's sound started: only then does the file name the app.
    private var recordedApp = false
    private let appBundleID: String?
    private let transcribe: ([Float]) async throws -> String
    private let writer: MeetingFileWriting
    private let names: [MeetingTranscript.Source: String]
    /// The transcript's first line, from the app's name and when the meeting started, the same at every write (#281).
    private let heading: (String?, Date) -> String
    private let fileTitle: (String?) -> String
    private let maximumSeconds: Double
    private let silenceHintSeconds: Double
    /// Tells the others apart at Stop (#112, part 3, D-83); nil when speaker separation is off.
    private let separate: (([Float]) async throws -> [MeetingSpeakers.Turn])?
    /// The others' sound of the whole meeting, kept in memory (16-bit) only for `separate`, emptied after it.
    private var othersAudio: [Int16] = []
    private var separated = false
    /// Telling the others apart after Stop.
    @Published private(set) var separating = false
    /// Names typed for the others' speakers after the meeting.
    @Published private(set) var speakerNames: [Int: String] = [:]
    private var cutters: [MeetingTranscript.Source: PieceCutter]
    /// Seconds already cut into pieces per source, so each piece knows when it started.
    private var cutSeconds: [MeetingTranscript.Source: Double] = [.me: 0, .others: 0]
    /// Seconds really delivered, for the log line; gaps are not in it.
    private var delivered: [MeetingTranscript.Source: Double] = [:]
    private var savingAgain = false
    private var queue: [(MeetingTranscript.Source, Double, [Float])] = []
    private var transcribing = false
    /// What happened to the sound, logged once at the end (#262, D-133).
    private var counts = MeetingCounts()
    private var logged = false
    /// Whether the app's sound was heard before the app quit.
    private var appHeard = false
    private var writing: Task<Void, Never>?
    private var pendingWrite = false
    private var lastWritten: String?
    private var timer: Timer?
    private var ticks = 0
    private var runningSince: TimeInterval?
    /// The meeting's clock stands still while the Mac sleeps: nothing is captured then, and a clock that ran on would put the
    /// whole sleep into the sound as silence (D-144). `demo check` sets another one.
    var uptime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    private var recordedBefore: Double = 0
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var finishWaiters: [CheckedContinuation<Void, Never>] = []
    /// Stops by itself when the call ends, and asks when that isn't sure (#264, D-135): the switch, read at start.
    let stopsAtCallEnd: Bool
    private var end: MeetingEnd?
    /// The recorded app's microphone and sound use from the call watch, nil while not known.
    private var callInput: Bool?
    private var callOutput: Bool?
    /// Since the last check: the app's sound had sound, a piece of my microphone had speech.
    private var othersHeard = false
    private var meSpoke = false
    /// The time for the end check; a stand-in on `demo check`.
    var clock: () -> Date = { Date() }

    init(appName: String?, appBundleID: String?, microphone: MeetingAudioSource, app: MeetingAudioSource?,
         microphoneOnlyReason: String? = nil, transcribe: @escaping ([Float]) async throws -> String,
         writer: MeetingFileWriting, names: [MeetingTranscript.Source: String],
         heading: @escaping (String?, Date) -> String, fileTitle: @escaping (String?) -> String,
         started: Date = Date(), maximumSeconds: Double = MeetingTranscript.maximumSeconds,
         silenceHintSeconds: Double = 30, separate: (([Float]) async throws -> [MeetingSpeakers.Turn])? = nil,
         stopsAtCallEnd: Bool = false) {
        self.stopsAtCallEnd = stopsAtCallEnd
        self.separate = app == nil ? nil : separate
        self.appName = appName
        self.appBundleID = appBundleID
        self.microphone = microphone
        self.app = app
        self.transcribe = transcribe
        self.writer = writer
        self.names = names
        self.heading = heading
        self.fileTitle = fileTitle
        self.started = started
        self.maximumSeconds = maximumSeconds
        self.silenceHintSeconds = silenceHintSeconds
        transcript = MeetingTranscript(started: started, appName: nil)
        let cutter = PieceCutter(pieceSeconds: MeetingTranscript.pieceSeconds, searchSeconds: MeetingTranscript.searchSeconds,
                                 earliestSeconds: MeetingTranscript.earliestSeconds)
        cutters = [.me: cutter, .others: cutter]
        if let microphoneOnlyReason { notices.append(.microphoneOnly(microphoneOnlyReason)) }
    }

    /// Starts both sources. The microphone failing fails the meeting; the app's sound failing leaves the microphone.
    func start() throws {
        microphone.onLevel { [weak self] level in self?.heard(level) }
        // The clock starts before the first source, so both are measured against it (#282, D-144).
        let begun = uptime()
        do { try microphone.start() } catch {
            microphone.stop()
            throw error
        }
        if let app {
            do {
                try app.start()
                recordedApp = true
                transcript.appName = appName
            } catch {
                app.stop()
                self.app = nil
                notices.append(.microphoneOnly(error.localizedDescription))
            }
        }
        if stopsAtCallEnd { end = MeetingEnd(recordsApp: recordedApp, at: clock()) }
        runningSince = begun
        keepsDisplayOn(true)
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()
        let lock: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.stop(.screenLocked) }
        }
        observers = [
            (workspace, workspace.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil,
                                              queue: .main, using: lock)),
            (distributed, distributed.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil,
                                                  queue: .main, using: lock)),
            (workspace, workspace.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil,
                                              queue: .main) { [weak self] note in
                let quit = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                MainActor.assumeIsolated { self?.appQuit(bundleID: quit) }
            }),
        ]
        Log.app.info("Meeting started: \(self.app == nil ? "microphone only" : "microphone and app", privacy: .public)")
    }

    var isActive: Bool { phase == .recording || phase == .paused }
    /// Recording, paused or still saving: quitting waits for it.
    var isBusy: Bool { isActive || phase == .finishing }
    /// The transcript as it would be written, for Copy when the file can't be.
    var markdown: String {
        transcript.markdown(names: names, heading: heading(recordedApp ? appName : nil, started), speakerName: speakerName)
    }

    /// The others' speakers found after the meeting, from 1.
    var speakers: [Int] { transcript.speakers }

    func speakerName(_ number: Int) -> String {
        speakerNames[number] ?? String(localized: "Speaker \(number)")
    }

    /// For `render-previews` only: the bar after a meeting whose others were told apart.
    func showFinishedForPreview(others: [MeetingTranscript.Piece], file: URL) {
        transcript.replaceOthers(with: others)
        fileURL = file
        phase = .finished(file)
    }

    /// For `render-previews` only: the bar after a transcript that couldn't be saved, its longest message (#265).
    func showFailedForPreview() {
        transcript.add(.init(source: .me, start: 0, text: "Preview"))
        phase = .failed(String(localized: "The meeting's transcript could not be saved in the notes folder. Copy it before you close this."))
    }

    /// For `render-previews` only: the bar while recording, asking "Stop recording?" (#264, D-135).
    func showQuestionForPreview(_ kind: MeetingEnd.Ask) {
        elapsed = 1_820
        notices = [.askStop(kind)]
    }

    /// For `render-previews` only: the bar after a meeting without a transcript, with its reason (#262, D-133).
    func showEmptyForPreview(_ reason: MeetingEmptyReason, notice: Notice? = nil) {
        emptyReason = reason
        if let notice { notices = [notice] }
        phase = .finished(nil)
    }

    /// Names the others' speakers in the file; a blank name keeps the number. A file changed since Murmeli wrote it
    /// (opened and edited meanwhile) is left alone and the bar says so, so no edit is lost.
    func rename(_ typed: [Int: String]) {
        guard case .finished = phase, let fileURL else { return }
        let onDisk = try? String(contentsOf: fileURL, encoding: .utf8)
        guard onDisk == lastWritten else {
            if !notices.contains(.namesNotSaved) { notices.append(.namesNotSaved) }
            return
        }
        speakerNames = typed.compactMapValues(MeetingSpeakers.cleanName)
        write()
    }

    /// Pausing stops both sources, so nothing is captured, not even into memory, until Resume.
    func pause() {
        guard phase == .recording else { return }
        microphone.stop()
        app?.stop()
        updateClock()
        take()
        runningSince = nil
        phase = .paused
        meter.reset()
    }

    /// The microphone's level: the louder of it and the app's last sound goes into the wave while recording (#274).
    private func heard(_ level: Float) {
        guard phase == .recording else { return }
        meter.push(max(level, app?.latestLevel ?? 0))
    }

    func resume() {
        guard phase == .paused else { return }
        do {
            try microphone.start()
        } catch {
            Log.app.error("Meeting microphone did not resume: \(error.localizedDescription, privacy: .public)")
            // Still paused, so nothing said until now is lost, and Resume can be pressed again (#281, D-143).
            microphone.stop()
            removeNotResumed()
            notices.append(.notResumed(error.localizedDescription))
            return
        }
        removeNotResumed()
        // The app's sound that doesn't come back is tried again while recording.
        if let app {
            do { try app.start() } catch {
                Log.app.error("Meeting app sound did not resume: \(error.localizedDescription, privacy: .public)")
            }
        }
        runningSince = uptime()
        phase = .recording
    }

    private func removeNotResumed() {
        notices.removeAll { if case .notResumed = $0 { true } else { false } }
    }

    /// Says which side can't be recorded right now, and takes it back once it is.
    private func noteDownSides() {
        func show(_ notice: Notice, _ down: Bool) {
            if !down { notices.removeAll { $0 == notice } } else if !notices.contains(notice) { notices.append(notice) }
        }
        show(.microphoneDown, microphone.isDown)
        show(.appSoundDown(appName ?? ""), app?.isDown ?? false)
    }

    /// Stops recording; the last pieces are transcribed and the file is written in the background.
    /// `separating: false` skips speaker separation (quitting: the live transcript is saved within seconds).
    func stop(_ reason: StopReason = .user, separating allowSeparation: Bool = true) {
        if !allowSeparation { separated = true; othersAudio = [] }
        guard isActive else { return }
        notices.removeAll {
            switch $0 {
            case .askStop, .notResumed, .microphoneDown, .appSoundDown: true
            default: false
            }
        }
        // The sources stop first, so the last moment before Stop is drained too.
        microphone.onLevel(nil)
        microphone.stop()
        app?.stop()
        updateClock()
        take()
        runningSince = nil
        phase = .finishing
        timer?.invalidate()
        timer = nil
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        for source in MeetingTranscript.Source.allCases {
            if let rest = cutters[source]?.finish() { enqueue(source, rest) }
        }
        if reason == .appQuit {
            notices.append(.appQuitStopped(appName ?? ""))
        } else if reason != .user {
            notices.append(.stopped(reason))
        }
        Log.app.info("Meeting stopped after \(Int(self.elapsed), privacy: .public) s")
        transcribeNext()
    }

    /// Waits until the file is written after Stop.
    func finished() async {
        switch phase {
        case .finished, .failed: return
        default: await withCheckedContinuation { finishWaiters.append($0) }
        }
    }

    /// Quitting: until the last piece is in the file. Telling the speakers apart is not waited for, since the live
    /// transcript is already written (D-83).
    func savedForQuit() async {
        if separating {
            // A piece that came in meanwhile is written after the write under way.
            while let write = writing { await write.value }
            return
        }
        await finished()
    }

    /// A transcript that exists only here (#281, D-143): its file couldn't be written, or, while the meeting still finishes, isn't
    /// yet, also when a write hangs. Asked about before it goes.
    var hasUnsavedTranscript: Bool {
        switch phase {
        case .failed, .finishing: return !transcript.isEmpty && lastWritten != markdown
        default: return false
        }
    }

    /// "Save again" after a failed save: into the meeting's file, or a new one when that is gone or was changed. False when it
    /// fails again or takes longer than `limit`; the transcript stays. It is a write like any other, so a piece that comes in
    /// meanwhile is written after it, and this waits for that one too.
    func saveAgain(with writer: MeetingFileWriting, limit: Double = 10) async -> Bool {
        guard hasUnsavedTranscript, !savingAgain else { return false }
        savingAgain = true
        defer { savingAgain = false }
        let deadline = ProcessInfo.processInfo.systemUptime + limit
        guard await noWrite(until: deadline) else { return false }
        let text = markdown, url = fileURL, known = lastWritten
        let title = fileTitle(recordedApp ? appName : nil), started = started
        writing = Task { @MainActor in
            do {
                if let url, await Self.holds(url, known) {
                    try await writer.update(text, at: url)
                } else {
                    fileURL = try await writer.create(text, title: title, date: started)
                }
                lastWritten = text
                notices.removeAll { $0 == .notSaved }
                if let fileURL { onWrite?(fileURL) }
                // A meeting that still finishes writes its last piece itself.
                if phase != .finishing { phase = .finished(fileURL) }
            } catch {
                Log.app.error("Meeting file not written again: \(Self.reason(error), privacy: .public)")
            }
            writing = nil
            if pendingWrite {
                pendingWrite = false
                write()
            } else if phase == .finishing, !transcribing, queue.isEmpty {
                finish()
            }
        }
        guard await noWrite(until: deadline) else { return false }
        return !hasUnsavedTranscript
    }

    /// Waits until no write is under way, at most until then: a folder that doesn't answer must not hold a quit for good.
    private func noWrite(until deadline: TimeInterval) async -> Bool {
        while writing != nil {
            if ProcessInfo.processInfo.systemUptime >= deadline { return false }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return true
    }

    /// Whether the file still holds what the meeting wrote last; off the main thread, since the folder may not answer.
    nonisolated private static func holds(_ url: URL, _ text: String?) async -> Bool {
        await Task.detached { (try? String(contentsOf: url, encoding: .utf8)).map { $0 == text } ?? false }.value
    }

    /// An error's kind for the log, never its text: that can name the file, and the file the call's app.
    private static func reason(_ error: Error) -> String { "\((error as NSError).domain) \((error as NSError).code)" }

    // MARK: - While recording

    private func tick() {
        if phase == .recording {
            // The clock first, so the silence hint is tested against now, not against the last tick (#192).
            updateClock()
            take()
            ticks += 1
            if ticks % 10 == 0 {
                microphone.refresh()
                app?.refresh()
            }
            noteDownSides()
            if elapsed >= maximumSeconds { stop(.limit) }
        }
        // Also while paused: a paused meeting whose call ends stops too (#264, AC8).
        checkEnd()
    }

    /// The app whose call the watch follows while this meeting records: only with the switch on and an app's sound
    /// recorded (#264, D-135).
    var watchedApp: String? {
        stopsAtCallEnd && recordedApp && app != nil && isActive ? appBundleID : nil
    }

    /// The call watch's read of the recorded app; nil when the read failed.
    func callActivity(input: Bool?, output: Bool?) {
        callInput = input
        callOutput = output
    }

    /// Whether the meeting ends by itself or asks (#264, D-135); every tick.
    func checkEnd() {
        guard isActive, var end else { return }
        // The app's flags only while its sound is recorded: after its tap failed on Resume they would be stale.
        let watched = recordedApp && app != nil
        let read = MeetingEnd.Read(appInput: watched ? callInput : nil, appOutput: watched ? callOutput : nil,
                                   othersSound: othersHeard, meSpeech: meSpoke, paused: phase == .paused,
                                   othersAudible: app?.hasHeardSound ?? appHeard,
                                   sideDown: microphone.isDown || app?.isDown ?? false)
        othersHeard = false
        meSpoke = false
        let action = end.update(read, at: clock())
        self.end = end
        switch action {
        case .stop(.callEnded):
            Log.app.info("Meeting stopped: the call ended")
            stop(.callEnded)
        case .stop(.unanswered):
            Log.app.info("Meeting stopped: no answer to the question")
            stop(.unanswered)
        case .ask(let kind):
            Log.app.info("Meeting asks whether to stop")
            removeQuestion()
            notices.append(.askStop(kind))
            // Said by VoiceOver too, since an unanswered question stops the meeting.
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                                 userInfo: [.announcement: MeetingNoticeView.text(for: .askStop(kind)),
                                            .priority: NSAccessibilityPriorityLevel.high.rawValue])
        case .withdraw:
            removeQuestion()
        case nil:
            break
        }
    }

    /// Keep recording: the question goes until its reason changes.
    func keepRecording() {
        end?.keep()
        removeQuestion()
    }

    private func removeQuestion() {
        notices.removeAll { if case .askStop = $0 { true } else { false } }
    }

    private func updateClock() {
        if let runningSince { elapsed = recordedBefore + uptime() - runningSince }
        recordedBefore = elapsed
        if runningSince != nil { runningSince = uptime() }
    }

    /// Takes what the sources captured into the cutters and queues the pieces that are complete.
    private func take() {
        let mine = microphone.drain()
        let theirs = app?.drain() ?? []
        // About -54 dBFS, MeetingSilence's gate: the others' sound as the end check hears it.
        if theirs.contains(where: { abs($0) > 0.002 }) { othersHeard = true }
        cut(.me, mine)
        if !microphone.hasHeardSound, !microphone.isDown, elapsed >= silenceHintSeconds, !notices.contains(.noMicrophoneSound) {
            notices.append(.noMicrophoneSound)
        }
        if app != nil {
            if separate != nil { keepOthers(theirs) }
            cut(.others, theirs)
            if let app, !app.hasHeardSound, !app.isDown, elapsed >= silenceHintSeconds,
               !notices.contains(where: { if case .noAppSound = $0 { true } else { false } }) {
                notices.append(.noAppSound(appName ?? ""))
            }
        }
    }

    /// Queues the pieces that are complete, and moves the source on when it delivered less than the clock ran (#282, D-144).
    private func cut(_ source: MeetingTranscript.Source, _ samples: [Float]) {
        let pieces = cutters[source, default: PieceCutter()].add(samples)
        for piece in pieces { enqueue(source, piece) }
        let waiting = cutters[source]?.waiting ?? 0
        guard let gap = MeetingTiming.gap(clock: elapsed, cut: cutSeconds[source] ?? 0, waiting: waiting, atCut: !pieces.isEmpty)
        else { return }
        if waiting > 0, pieces.isEmpty, let rest = cutters[source]?.finish() { enqueue(source, rest) }
        cutSeconds[source, default: 0] += gap
        // Told apart later by its place in the sound, so the gap is there too, before what came after it.
        if source == .others, separate != nil {
            othersAudio.insert(contentsOf: repeatElement(0, count: Int(gap * 16_000)),
                               at: max(0, othersAudio.count - (cutters[source]?.waiting ?? 0)))
        }
    }

    private func enqueue(_ source: MeetingTranscript.Source, _ samples: [Float]) {
        let start = cutSeconds[source] ?? 0
        cutSeconds[source, default: 0] += Double(samples.count) / 16_000
        delivered[source, default: 0] += Double(samples.count) / 16_000
        counts.pieces += 1
        // A piece without speech is not transcribed: the model would only guess at it (#262, D-133).
        guard MeetingSilence.hasSpeech(samples, steadyCounts: source == .others) else {
            counts.silent += 1
            return
        }
        if source == .me { meSpoke = true }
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
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { counts.empty += 1 }
                transcript.add(.init(source: source, start: start, text: text))
                write()
            } catch {
                counts.failed += 1
                if !notices.contains(.piecesFailed) { notices.append(.piecesFailed) }
                Log.app.error("Meeting piece failed: \(error.localizedDescription, privacy: .public)")
            }
            transcribing = false
            transcribeNext()
        }
    }

    /// Appends to the kept sound; `append(contentsOf:)` grows the buffer geometrically, so a tick never copies the
    /// whole meeting.
    private func keepOthers(_ samples: [Float]) {
        othersAudio.append(contentsOf: samples.lazy.map { Int16(max(-1, min(1, $0)) * 32_767) })
    }

    /// After the live transcript is written: the others' sound is told apart by speaker and each turn transcribed
    /// again, replacing "Others". With one speaker, no sound, clearly fewer words than live, or a failure, "Others"
    /// stays as it was.
    private func separateSpeakers(_ separate: @escaping ([Float]) async throws -> [MeetingSpeakers.Turn]) {
        let kept = othersAudio
        othersAudio = []
        let live = transcript.pieces.filter { $0.source == .others }
        guard kept.count >= 16_000, !live.isEmpty else {
            finish()
            return
        }
        separating = true
        let transcribe = transcribe
        Task { @MainActor in
            do {
                // Converted off the main thread: an hour is 57 million samples.
                let audio = await Task.detached(priority: .userInitiated) { kept.map { Float($0) / 32_767 } }.value
                let turns = try await separate(audio)
                let pieces = try await Self.transcribeTurns(turns, of: audio, transcribe: transcribe)
                if Set(pieces.map(\.speaker)).count >= 2,
                   MeetingSpeakers.keepsEnough(separated: pieces.map(\.text), live: live.map(\.text)) {
                    transcript.replaceOthers(with: pieces)
                } else if !pieces.isEmpty {
                    Log.app.info("Speakers not used: \(Set(pieces.map(\.speaker)).count, privacy: .public) speakers, fewer words than live")
                }
            } catch {
                notices.append(.speakersFailed)
                Log.app.error("Speaker separation failed: \(error.localizedDescription, privacy: .public)")
            }
            separating = false
            finish()
        }
    }

    /// Each turn of the others' sound transcribed on its own, labeled with its speaker; empty with fewer than two
    /// speakers, since one speaker reads better as "Others". Also used by `Murmeli meeting-speakers`.
    static func transcribeTurns(_ turns: [MeetingSpeakers.Turn], of audio: [Float],
                                transcribe: ([Float]) async throws -> String) async throws -> [MeetingTranscript.Piece] {
        guard Set(turns.map(\.speaker)).count >= 2 else { return [] }
        var pieces: [MeetingTranscript.Piece] = []
        for (index, turn) in turns.enumerated() {
            let previousEnd = index > 0 ? turns[index - 1].end : 0
            let nextStart = index + 1 < turns.count ? turns[index + 1].start : .infinity
            for piece in MeetingSpeakers.pieces(of: turn, previousEnd: previousEnd, nextStart: nextStart, in: audio)
            where MeetingSilence.hasSpeech(piece.samples, steadyCounts: true) {
                let text = try await transcribe(FileTranscription.padded(piece.samples))
                pieces.append(.init(source: .others, start: piece.start, text: text, speaker: turn.speaker))
            }
        }
        return pieces
    }

    func appQuit(bundleID: String?) {
        guard isActive, let bundleID, bundleID == appBundleID, let app else { return }
        // With the automatic stop on, the app quitting ends the meeting (#264, D-135, amends D-82).
        if stopsAtCallEnd {
            stop(.appQuit)
            return
        }
        app.stop()
        appHeard = app.hasHeardSound
        if phase == .recording {
            updateClock()
            take()
        }
        if let rest = cutters[.others]?.finish() { enqueue(.others, rest) }
        self.app = nil
        notices.removeAll { if case .appSoundDown = $0 { true } else { false } }
        notices.append(.appQuit(appName ?? ""))
    }

    // MARK: - The file

    /// Writes the file now, or right after the write under way; never two at once, always the newest text.
    private func write() {
        if case .failed = phase { return }
        guard writing == nil else {
            pendingWrite = true
            return
        }
        guard !transcript.isEmpty else { return }
        let text = markdown
        let url = fileURL
        let title = fileTitle(recordedApp ? appName : nil)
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
                notices.removeAll { $0 == .notSaved }
                if let fileURL { onWrite?(fileURL) }
            } catch {
                Log.app.error("Meeting file not written: \(Self.reason(error), privacy: .public)")
                // With pieces still to come the next one tries again; only the last write decides (#281, D-143).
                if phase == .finishing, !transcribing, queue.isEmpty {
                    writing = nil
                    pendingWrite = false
                    end(.failed(String(localized: "The meeting's transcript could not be saved in the notes folder. Copy it before you close this.")))
                    return
                }
                if case .finished = phase {
                    // Names written after the meeting: nothing retries, so say it once.
                    if !notices.contains(.namesNotSaved) { notices.append(.namesNotSaved) }
                } else if !notices.contains(.notSaved) {
                    notices.append(.notSaved)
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
        if separating { return }
        if let separate, !separated {
            separated = true
            separateSpeakers(separate)
            return
        }
        if !transcript.isEmpty, lastWritten != markdown {
            write()
            return
        }
        if transcript.isEmpty, counts.failed > 0 {
            end(.failed(String(localized: "The speech model could not transcribe this meeting. Check Settings → Languages.")))
            return
        }
        if transcript.isEmpty {
            emptyReason = MeetingEmptyReason.reason(microphoneHeard: microphone.hasHeardSound,
                                                    appHeard: recordedApp ? app?.hasHeardSound ?? appHeard : nil,
                                                    counts: counts)
        }
        end(.finished(fileURL))
    }

    private func end(_ phase: Phase) {
        // The kept sound never outlives the meeting, also when it ends failed before separation.
        othersAudio = []
        if !logged {
            logged = true
            counts.secondsMe = delivered[.me] ?? 0
            counts.secondsOthers = delivered[.others] ?? 0
            counts.microphoneChannels = microphone.inputChannels
            counts.echoCancellation = microphone.cancelsEcho
            // Counts only, at a level the Mac keeps, so an empty meeting can be explained (#262, D-133).
            Log.app.notice("\(self.counts.logLine, privacy: .public)")
        }
        self.phase = phase
        finishWaiters.forEach { $0.resume() }
        finishWaiters = []
    }
}

/// Asks macOS to leave the display on, once at a time (#289, D-151).
@MainActor
final class DisplayAwake {
    static let shared = DisplayAwake()
    private var activity: NSObjectProtocol?

    func set(_ on: Bool) {
        if on, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .userInitiated],
                                                             reason: "Recording a meeting")
        } else if !on, let current = activity {
            ProcessInfo.processInfo.endActivity(current)
            activity = nil
        }
    }
}
