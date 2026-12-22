import AppKit
import AVFoundation
import MurmeliKit

/// Your microphone in a meeting: the dictation recorder with echo cancellation on (#112, D-82).
final class MeetingMicrophone: MeetingAudioSource {
    private let recorder = AudioRecorder()
    private let deviceUID: String?
    /// What was captured before a restart, handed out with the next drain.
    private var carried: [Float] = []
    /// Sound heard before a restart or a pause, which start the recorder afresh (#262, D-133).
    private var heardBefore = false
    /// Started and not stopped since: a restart that failed is tried again (#281, D-143).
    private var wanted = false

    /// `cancelsEcho: false` only for `Murmeli meeting-microphone --no-echo`, to compare (#262, D-133).
    init(deviceUID: String?, cancelsEcho: Bool = true) {
        self.deviceUID = deviceUID
        recorder.cancelsEcho = cancelsEcho
        // A device change (headphones connected, the default input switched) stops the engine: start it again on
        // the chosen microphone, else on the default one, so "Me" never falls silent for the rest of the meeting.
        recorder.onInterrupted = { [weak self] in self?.restart() }
    }

    func start() throws {
        wanted = true
        try begin()
    }

    /// The chosen microphone if it can record, else the default input, as a dictation does (D-26).
    private func begin() throws {
        switch AudioDevices.inputChoice(preferredUID: deviceUID) {
        case .preferred(let uid):
            do { try recorder.start(deviceUID: uid) } catch {
                Log.audio.error("The chosen microphone did not start, using the default input: \(error.localizedDescription, privacy: .public)")
                try recorder.start(deviceUID: nil)
            }
        case .systemDefault: try recorder.start(deviceUID: nil)
        case .none: throw RecorderError.noInputDevice
        }
    }

    var isDown: Bool { wanted && !recorder.isRecording }

    /// Every few seconds: a microphone that went away is started again once one is there.
    func refresh() {
        guard isDown else { return }
        carried += recorder.drain()
        do {
            try begin()
            Log.audio.info("Meeting microphone is back")
        } catch {
            Log.audio.info("Meeting microphone is still away")
        }
    }

    func stop() {
        wanted = false
        carried += recorder.drain()
        heardBefore = hasHeardSound
        recorder.stop()
    }
    func drain() -> [Float] {
        defer { carried = [] }
        return carried + recorder.drain()
    }
    /// False while only exact silence came from the microphone since the meeting started (#262, D-133).
    var hasHeardSound: Bool { heardBefore || recorder.hasHeardSound }
    /// The microphone's level per buffer, on the main thread (#274): it sets the pace of the meeting bar's wave.
    func onLevel(_ handler: ((Float) -> Void)?) { recorder.onLevel = handler }
    /// The microphone's channels and whether echo cancellation is on, for the meeting's log line.
    var inputChannels: Int { recorder.inputChannels }
    var cancelsEcho: Bool { recorder.echoActive }

    private func restart() {
        guard recorder.isRecording else { return }
        carried += recorder.drain()
        heardBefore = hasHeardSound
        do {
            try begin()
        } catch {
            // The engine stopped with the device: `refresh` tries again.
            recorder.stop()
            Log.audio.error("Meeting microphone did not restart: \(error.localizedDescription, privacy: .public)")
        }
    }
}

extension AppAudioTap: MeetingAudioSource {}

/// The meeting's file in the notes folder (D-42): made like a voice note, never over an existing file, then replaced
/// with the longer transcript as the meeting goes on. Off the main thread (D-31).
struct MeetingNoteWriter: MeetingFileWriting {
    let folder: URL
    let createFolder: Bool

    func create(_ text: String, title: String, date: Date) async throws -> URL {
        let folder = folder
        let createFolder = createFolder
        return try await Task.detached {
            try NoteStore.write(text, title: title, date: date, to: folder, createFolder: createFolder)
        }.value
    }

    func update(_ text: String, at url: URL) async throws {
        try await Task.detached {
            var coordinationError: NSError?
            var writeError: Error?
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { target in
                do { try Data(text.utf8).write(to: target, options: .atomic) } catch { writeError = error }
            }
            if let error = coordinationError ?? writeError { throw error }
        }.value
    }
}

/// An app a meeting can record, for the picker.
struct MeetingAppChoice: Identifiable, Hashable {
    let bundleID: String
    let name: String
    /// Core Audio knows it: it has played sound since it started, so a call is likely running in it.
    let playsSound: Bool
    var id: String { bundleID }

    /// The apps that are running, the ones with sound first, then by name. Murmeli itself is left out.
    @MainActor
    static func running() -> [MeetingAppChoice] {
        let own = Bundle.main.bundleIdentifier
        let apps = NSWorkspace.shared.runningApplications.compactMap { app -> MeetingAppChoice? in
            guard app.activationPolicy == .regular, let id = app.bundleIdentifier, id != own else { return nil }
            return MeetingAppChoice(bundleID: id, name: app.localizedName ?? id,
                                    playsSound: !AppAudioTap.processes(bundleID: id).isEmpty)
        }
        return apps.sorted { ($0.playsSound ? 0 : 1, $0.name.lowercased()) < ($1.playsSound ? 0 : 1, $1.name.lowercased()) }
    }
}
