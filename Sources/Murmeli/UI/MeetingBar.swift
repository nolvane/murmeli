import AppKit
import AVFoundation
import Combine
import MurmeliKit
import SwiftUI

/// Recording a meeting (#112, part 2, D-82): the reminder before every start, opened from the menu or, when a call starts
/// in another app, by itself (#226, D-119), then a small floating bar while it records (the design system's MeetingBar,
/// `docs/design.md` 4.6). The bar never takes focus from the meeting app.
@MainActor
final class MeetingController: ObservableObject {
    enum Stage {
        case hidden
        /// The reminder card with the app picker, before every start.
        case reminder
        case session(MeetingSession)
    }

    @Published private(set) var stage: Stage = .hidden
    @Published private(set) var choices: [MeetingAppChoice] = []
    /// The chosen app's bundle ID; nil records your microphone only. Changed on an offered card, it counts as touching it,
    /// also with VoiceOver, whose presses don't arrive as clicks (#226).
    @Published var selection: String? {
        didSet { if offered != nil, selection != oldValue { touched = true } }
    }
    @Published private(set) var startError: String?

    /// Recording another app's sound needs macOS 14.2 (Core Audio process taps).
    let canTapApps: Bool
    /// Noticing a call in another app needs the same (#226, D-119): Core Audio tells the apps' processes apart from 14.2 on.
    nonisolated static var canNoticeCalls: Bool {
        if #available(macOS 14.2, *) { return true }
        return false
    }
    /// The app a call was noticed in, while its reminder is shown and nobody answered it (#226, D-119).
    @Published private(set) var offered: String?
    /// A meeting records, is paused or saves its last pieces, for the Meetings page's button (#240).
    @Published private(set) var busy = false
    /// Open after a meeting: the meeting in its page of the main window (#240, AC10); without it, the file's own app.
    var showInApp: ((URL) -> Void)?
    /// The offered reminder was clicked or typed into: it no longer goes away when the call ends.
    private(set) var touched = false
    /// The running apps the reminder offers; stand-ins on `demo check`.
    var runningApps: () -> [MeetingAppChoice] = { MeetingAppChoice.running() }
    /// The reminder was answered, Cancel or Start recording: the calls going on now aren't offered again.
    var onAnswer: () -> Void = {}
    /// Follows the recorded app's call while a meeting records it with the automatic stop on, nil when none (#264, D-135).
    var watchMeeting: (String?) -> Void = { _ in }
    /// Tells the others apart at Stop (#112, part 3, D-83).
    let speakers = SpeakerSeparator()
    var settingsForViews: AppSettings { settings }
    /// The names typed after a meeting, by speaker number.
    @Published var typedNames: [Int: String] = [:]
    /// The speakers' name fields are shown in the bar after the meeting.
    @Published private(set) var naming = false
    private let engine: TranscriptionEngine
    private let settings: AppSettings
    private let notes: NoteStore
    private let cleanup: () -> FileTranscriber.Cleanup
    private var panel: NSPanel?
    /// The panel's top centre: kept when its content grows or shrinks, moved only by a drag (#225).
    private var anchor: NSPoint?
    private var placing = false
    /// The bar was moved with the mouse: it stays there as far as the displays allow (#284, D-150).
    private var dragged = false
    /// The displays when the bar was last placed: a move after they changed is macOS's, not yours.
    private var displays: [NSRect] = []
    private var panelObservers: [NSObjectProtocol] = []
    /// The shown session's subscriptions, replaced with each meeting so an earlier one never acts on the bar.
    private var cancellables: Set<AnyCancellable> = []
    private var hideTask: Task<Void, Never>?

    init(engine: TranscriptionEngine, settings: AppSettings, notes: NoteStore,
         cleanup: @escaping () -> FileTranscriber.Cleanup) {
        self.engine = engine
        self.settings = settings
        self.notes = notes
        self.cleanup = cleanup
        if #available(macOS 14.2, *) { canTapApps = true } else { canTapApps = false }
    }

    /// A meeting is recording or paused: dictation waits until it ends.
    var isRecording: Bool {
        if case .session(let session) = stage { return session.isActive }
        return false
    }

    /// Recording, paused or still saving its last pieces: quitting waits, and no second meeting starts.
    var isBusy: Bool {
        if case .session(let session) = stage { return session.isBusy }
        return false
    }

    /// The reminder, the bar or the naming card is shown: no call is offered meanwhile (#226).
    var isShown: Bool {
        if case .hidden = stage { return false }
        return true
    }

    /// Whether the meeting under way writes this file.
    func isWriting(_ url: URL) -> Bool {
        guard case .session(let session) = stage, session.isBusy, let file = session.fileURL else { return false }
        return file.standardizedFileURL == url.standardizedFileURL
    }

    /// The menu item: shows the reminder, stops the meeting under way, or shows the bar while it saves.
    func toggle() {
        if case .session(let session) = stage, session.isBusy {
            if session.isActive { session.stop() }
            show()
        } else {
            afterUnsaved { [weak self] in self?.showReminder() }
        }
    }

    /// Quitting: stops the meeting and waits for its file, at most 15 s, so quitting never hangs: whichever comes first,
    /// without waiting for the other (#281, D-143).
    func stopForQuit() async {
        guard case .session(let session) = stage, session.isBusy else { return }
        session.stop(separating: false)
        let limit = quitLimit
        await withCheckedContinuation { continuation in
            let once = Once(continuation)
            Task { @MainActor in
                await session.savedForQuit()
                once.resume()
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(limit))
                once.resume()
            }
        }
    }

    /// Shorter on `demo check`.
    var quitLimit = 15.0

    @MainActor
    private final class Once {
        private var continuation: CheckedContinuation<Void, Never>?
        init(_ continuation: CheckedContinuation<Void, Never>) { self.continuation = continuation }
        func resume() {
            continuation?.resume()
            continuation = nil
        }
    }

    // MARK: - A transcript that couldn't be saved (#281, D-143)

    enum UnsavedAnswer { case saveAgain, cancel, discard }

    /// Asks before a transcript that is only in memory goes; a stand-in on `demo check`.
    var askAboutUnsaved: () -> UnsavedAnswer = MeetingController.askWithAlert
    private var askingAboutUnsaved = false

    var hasUnsavedTranscript: Bool {
        if case .session(let session) = stage { return session.hasUnsavedTranscript }
        return false
    }

    /// Whether the transcript shown may go: saved, saved again now, or let go by you. False keeps it and the bar.
    func mayLetGo() async -> Bool {
        guard !askingAboutUnsaved else { return false }
        askingAboutUnsaved = true
        defer { askingAboutUnsaved = false }
        while hasUnsavedTranscript {
            switch askAboutUnsaved() {
            case .cancel: return false
            case .discard: return true
            case .saveAgain: await saveAgain()
            }
        }
        return true
    }

    private func afterUnsaved(_ action: @escaping () -> Void) {
        guard hasUnsavedTranscript else { return action() }
        Task { if await mayLetGo() { action() } }
    }

    /// "Save again" in the bar and in the question, into the notes folder in use now.
    func saveAgain() async {
        guard case .session(let session) = stage else { return }
        _ = await session.saveAgain(with: MeetingNoteWriter(folder: notes.folder, createFolder: notes.usesDefaultFolder))
    }

    private static func askWithAlert() -> UnsavedAnswer {
        let alert = NSAlert()
        alert.messageText = String(localized: "This meeting's transcript isn't saved")
        alert.informativeText = String(localized: "It could not be written into the notes folder. If you go on without saving it, it is lost.")
        alert.addButton(withTitle: String(localized: "Save again"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.addButton(withTitle: String(localized: "Don't keep"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .saveAgain
        case .alertThirdButtonReturn: return .discard
        default: return .cancel
        }
    }

    func showReminder() {
        showReminder(choosing: nil, takesKeys: true)
    }

    /// A call started in this app (#226, D-119): the reminder with the app chosen, without taking the keys, so typing,
    /// Return and Esc stay with the call. Only while nothing else is shown; nothing records until Start recording (D-82).
    func offer(_ app: String) {
        guard !isShown, canTapApps else { return }
        // Read once: each app's audio processes are asked on the main thread.
        let running = runningApps()
        guard running.contains(where: { $0.bundleID == app }) else { return }
        showReminder(choosing: app, takesKeys: false, running: running)
        offered = app
    }

    /// The call's app let go of the microphone: an offered reminder nobody touched goes away by itself.
    func withdrawOffer() {
        guard offered != nil, case .reminder = stage else { return }
        offered = nil
        if !touched {
            stage = .hidden
            panel?.orderOut(nil)
        }
    }

    private func showReminder(choosing app: String?, takesKeys: Bool, running: [MeetingAppChoice]? = nil) {
        hideTask?.cancel()
        choices = canTapApps ? running ?? runningApps() : []
        if let app, choices.contains(where: { $0.bundleID == app }) { selection = app }
        if selection == nil || !choices.contains(where: { $0.bundleID == selection }) {
            selection = choices.first(where: \.playsSound)?.bundleID
        }
        startError = nil
        offered = nil
        touched = false
        stage = .reminder
        show()
        // The reminder takes the keys (Return starts, Esc cancels) without activating Murmeli; never on `demo check`'s
        // stage, which must not take the keyboard from the app you use (#190, D-98).
        UIProbe.saw("meeting.reminder.keys", item: takesKeys ? "takes" : "leaves")
        if takesKeys, WindowStage.area == nil { panel?.makeKey() }
    }

    /// Closes the reminder, the bar or the naming card. Either answers the calls going on (#226): Cancel on the reminder, or
    /// a recording's end, which may have started before the call's app took the microphone.
    func cancel() {
        if isShown { onAnswer() }
        offered = nil
        stage = .hidden
        panel?.orderOut(nil)
    }

    /// "Start recording" on the reminder: only now does anything record.
    func start() {
        // Pieces wait for the model; a model that isn't there or failed would hold the whole meeting.
        switch engine.state {
        case .ready, .loading, .compiling: break
        default:
            startError = String(localized: "The speech model isn't ready. Check Settings → Languages, then start again.")
            return
        }
        let chosen = choices.first { $0.bundleID == selection }
        var app: AppAudioTap?
        var reason: String?
        if !canTapApps {
            reason = AppAudioTapError.unsupportedSystem.localizedDescription
        } else if let chosen {
            do { app = try AppAudioTap(bundleID: chosen.bundleID) } catch { reason = error.localizedDescription }
        }
        let engine = engine
        let cleanup = cleanup
        let speakers = speakers
        let useSpeakers = settings.meetingSpeakers && SpeakerSeparator.isSupported
        let separate: (([Float]) async throws -> [MeetingSpeakers.Turn])? =
            useSpeakers ? { samples in try await speakers.separate(samples) } : nil
        if useSpeakers { Task { try? await speakers.prepare() } }
        let session = MeetingSession(
            appName: chosen?.name, appBundleID: chosen?.bundleID,
            microphone: MeetingMicrophone(deviceUID: settings.microphoneUID), app: app, microphoneOnlyReason: reason,
            transcribe: { samples in try await Self.transcribe(samples, engine: engine, cleanup: cleanup()) },
            writer: MeetingNoteWriter(folder: notes.folder, createFolder: notes.usesDefaultFolder),
            names: Self.sourceNames, heading: Self.heading, fileTitle: Self.fileTitle,
            separate: separate, stopsAtCallEnd: settings.stopMeetingsAtCallEnd)
        // The Meetings page lists the file as soon as it is made and shows it growing (#240, AC9).
        session.onWrite = { [weak notes] url in notes?.changed(url) }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: break
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
            startError = String(localized: "Allow Murmeli to use the microphone, then start again.")
            return
        default:
            startError = String(localized: "Murmeli has no access to the microphone. Allow it under Privacy & Security → Microphone in System Settings.")
            return
        }
        do {
            try session.start()
        } catch {
            startError = error.localizedDescription
            return
        }
        onAnswer()
        offered = nil
        present(session)
        if settings.playSounds { Sounds.playStart() }
    }

    /// Shows the bar for a session that has started.
    func present(_ session: MeetingSession) {
        cancellables = []
        hideTask?.cancel()
        naming = false
        typedNames = [:]
        stage = .session(session)
        session.$phase
            .sink { [weak self, weak session] phase in
                guard let self, let session, case .session(let shown) = stage, shown === session else { return }
                busy = phase == .recording || phase == .paused || phase == .finishing
                // The call watch follows the app only while the meeting records or is paused (#264, D-135).
                watchMeeting(phase == .recording || phase == .paused ? session.watchedApp : nil)
                if case .finished(let url) = phase, let url { notes.saved(url) }
                if case .finished = phase { hideLater() }
                if phase == .finishing, settings.playSounds { Sounds.playStop() }
            }
            .store(in: &cancellables)
        show()
    }

    func close() {
        if case .session(let session) = stage, session.isBusy { return }
        afterUnsaved { [weak self] in self?.cancel() }
    }

    /// The reminder's switch: turning it on downloads the speaker model when it isn't there (the switch's caption
    /// says so, which is the confirmation).
    func setSpeakers(_ on: Bool) {
        if offered != nil { touched = true }
        settings.meetingSpeakers = on
        if on { Task { try? await speakers.prepare() } }
    }

    /// "Name speakers…" after a meeting: the bar shows a field per speaker and stays until Save or Cancel.
    func startNaming() {
        guard case .session(let session) = stage else { return }
        hideTask?.cancel()
        typedNames = session.speakerNames
        naming = true
        if WindowStage.area == nil { panel?.makeKey() }
    }

    func saveNames() {
        guard case .session(let session) = stage else { return }
        session.rename(typedNames)
        naming = false
        hideLater()
    }

    /// The panel, for `demo check` (#225).
    var panelForChecks: NSPanel? { panel }

    /// For `demo check` only: the reminder with its longest error (#225).
    func showStartErrorForChecks() {
        startError = String(localized: "Murmeli has no access to the microphone. Allow it under Privacy & Security → Microphone in System Settings.")
    }

    /// For `render-previews` only: a fixed app list and the naming card open.
    func showForPreview(choices: [MeetingAppChoice]? = nil, naming: Bool = false) {
        if let choices {
            self.choices = choices
            selection = choices.first?.bundleID
        }
        self.naming = naming
    }

    func cancelNaming() {
        naming = false
        hideLater()
    }

    /// The meeting's question "Stop recording?" (#264, D-135): Stop, or Keep recording.
    func stopFromQuestion() {
        if case .session(let session) = stage { session.stop() }
    }

    func keepRecording() {
        if case .session(let session) = stage { session.keepRecording() }
    }

    /// The call watch's read of the meeting's app (#264, D-135).
    func callActivity(input: Bool?, output: Bool?) {
        if case .session(let session) = stage { session.callActivity(input: input, output: output) }
    }

    /// Puts the transcript on the clipboard when its file couldn't be written.
    func copyTranscript() {
        guard case .session(let session) = stage else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(session.markdown, forType: .string)
    }

    func openFile() {
        guard case .session(let session) = stage, let url = session.fileURL else { return }
        if let showInApp { return showInApp(url) }
        // Something else in the file's place is shown, not opened (D-154).
        if PlainFile.isRegular(url) { NSWorkspace.shared.open(url) } else { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    /// System Settings at the system audio recording permission.
    func openSoundPermission() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// System Settings → Sound, where the input is chosen and its level set (#262, D-133).
    func openSoundInput() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension?input") {
            NSWorkspace.shared.open(url)
        }
    }

    static var sourceNames: [MeetingTranscript.Source: String] {
        [.me: String(localized: "Me"), .others: String(localized: "Others")]
    }

    /// The file's title after the date, never anything said in the meeting.
    static func fileTitle(appName: String?) -> String {
        if let appName { return String(localized: "Meeting \(appName)") }
        return String(localized: "Meeting")
    }

    static func heading(appName: String?, date: Date) -> String {
        let when = date.formatted(date: .long, time: .shortened)
        if let appName { return String(localized: "Meeting in \(appName), \(when)") }
        return String(localized: "Meeting, \(when)")
    }

    /// One piece through the speech model, cleaned up like a dictation; waits while the model loads.
    private static func transcribe(_ samples: [Float], engine: TranscriptionEngine,
                                   cleanup: FileTranscriber.Cleanup) async throws -> String {
        if !engine.isReady {
            for await state in engine.$state.values {
                if state == .ready { break }
                if case .failed = state { throw CancellationError() }
            }
        }
        let raw = try await engine.transcribe(samples, boost: !cleanup.dictionary.boostTerms.isEmpty,
                                              script: SpeechLanguages.commonScript(of: cleanup.languages))
        return await Task.detached { FileTranscriber.clean(raw, cleanup) }.value
    }

    private func hideLater() {
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled else { return }
            self?.close()
        }
    }

    // MARK: - The panel

    private func show() {
        let panel = panel ?? makePanel()
        self.panel = panel
        if !panel.isVisible { position(panel) }
        panel.orderFrontRegardless()
    }

    /// The panel takes its content's size (#225): a fixed size cut the reminder off at every edge.
    private func makePanel() -> NSPanel {
        let panel = MeetingPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 220),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.onTouch = { [weak self] in self?.touched = true }
        let host = NSHostingView(rootView: MeetingBarView(controller: self))
        host.sizingOptions = [.minSize, .intrinsicContentSize, .maxSize]
        panel.contentView = host
        let center = NotificationCenter.default
        panelObservers = [
            center.addObserver(forName: NSWindow.didResizeNotification, object: panel, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.keepAnchor() }
            },
            center.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, !self.placing, let panel = self.panel, NSScreen.screens.map(\.frame) == self.displays
                    else { return }
                    self.anchor = NSPoint(x: panel.frame.midX, y: panel.frame.maxY)
                    self.dragged = true
                }
            },
            center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.displaysChanged() }
            },
        ]
        return panel
    }

    /// Puts the panel back at its top centre after a size change, inside the screen's visible part (D-50).
    private func keepAnchor() {
        guard let panel, let anchor, !placing else { return }
        placing = true
        defer { placing = false }
        let size = panel.frame.size
        let origin = NSPoint(x: (anchor.x - size.width / 2).rounded(), y: anchor.y - size.height)
        if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
        HostingWindowController<EmptyView>.fit(panel)
    }

    /// Top centre of the screen the pointer is on, below the menu bar, where a call's own controls rarely are.
    private func position(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let frame = WindowStage.area ?? screen?.visibleFrame else { return }
        place(panel, in: frame)
    }

    /// The displays or the Dock changed (#284, D-150): a bar you moved stays where it is as far as it fits, any other goes to
    /// its usual place on the display it is on, or on the nearest one when that is gone.
    func displaysChanged() {
        defer { displays = NSScreen.screens.map(\.frame) }
        guard let panel, panel.isVisible, let anchor else { return }
        // A point of the bar itself, just under its top.
        let point = NSPoint(x: anchor.x, y: anchor.y - 10)
        let areas = WindowStage.area.map { [$0] } ?? NSScreen.screens.map(\.frame)
        if dragged, areas.contains(where: { NSMouseInRect(point, $0, false) }) { return keepAnchor() }
        let area = WindowStage.area ?? OverlayController.visibleFrame(nearest: point)
        place(panel, in: area)
    }

    private func place(_ panel: NSPanel, in frame: NSRect) {
        dragged = false
        displays = NSScreen.screens.map(\.frame)
        // The capsule's or card's top `gap` below the menu bar: the panel's top padding is part of it (#265).
        anchor = NSPoint(x: frame.midX, y: frame.maxY - (MeetingBarLayout.gap - MeetingBarLayout.topPadding))
        keepAnchor()
    }
}

/// A borderless panel that can take the keys for the reminder's Return and Esc, without activating Murmeli.
private final class MeetingPanel: NSPanel {
    /// A click or a key in the panel: an offered reminder stays when the call ends (#226).
    var onTouch: () -> Void = {}

    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown].contains(event.type) { onTouch() }
        super.sendEvent(event)
    }
}

// MARK: - Views

/// Wraps its content at `maxWidth`, but no wider than it needs, also under `fixedSize()` (#265): a `frame(maxWidth:)`
/// there only clamps the width of the unwrapped text and keeps its one-line height, so a longer message was cut.
struct WrapWidth: Layout {
    let maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let width = min(content.sizeThatFits(.unspecified).width, proposal.width ?? maxWidth, maxWidth)
        return content.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

/// The meeting bar's size and place (#265): as high as the dictation pill, `gap` below the menu bar.
enum MeetingBarLayout {
    static let capsule: CGFloat = 44
    /// The marmot's circle and the round buttons, as large as the pill's status light.
    static let circle: CGFloat = 30
    /// From the menu bar's bottom to the capsule's or card's top (the owner's choice: a little, natural distance).
    static let gap: CGFloat = 8
    /// The panel's padding above its content, never more than `gap`, so `fit()` can keep it inside the visible area.
    static let topPadding: CGFloat = 8
    static let padding: CGFloat = 16
    /// The panel's content, for the UI check's measure of the capsule.
    static let space = "meetingBar"
}

struct MeetingBarView: View {
    @ObservedObject var controller: MeetingController

    var body: some View {
        Group {
            switch controller.stage {
            case .hidden: EmptyView()
            case .reminder: MeetingReminderCard(controller: controller)
            case .session(let session): MeetingSessionBar(session: session, controller: controller)
            }
        }
        // Room for the glass's shadow before macOS 26 (12 pt radius, 4 pt down): less above, where it barely reaches.
        .padding(.top, MeetingBarLayout.topPadding)
        .padding([.horizontal, .bottom], MeetingBarLayout.padding)
        .coordinateSpace(name: MeetingBarLayout.space)
        .fixedSize()
        .murmeliLook(onGlass: true)
    }
}

/// Liquid Glass on macOS 26 and later, a frosted material before, as the dictation pill does.
private struct MeetingGlass<S: InsettableShape>: ViewModifier {
    let shape: S

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.primary.opacity(0.08), lineWidth: 1))
                .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
        }
    }
}

/// "Let everyone know you are recording": before every start, nothing records until "Start recording".
struct MeetingReminderCard: View {
    @ObservedObject var controller: MeetingController

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            MarmotFigure()
                .frame(width: 32, height: 36)
                .padding(4)
                .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 8) {
                // Meetings are still being tried out (#267, D-134): the tag at the headline's end.
                HStack(alignment: .firstTextBaseline, spacing: DesignScale.s) {
                    Text("Let everyone know you are recording")
                        .font(.look(.section))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    BetaTag(onGlass: true).uiProbe("beta.reminder")
                }
                // VoiceOver reads the headline with its tag.
                .accessibilityElement(children: .combine)
                // The card's one line (#225, D-117): the title says to tell the others, this why it matters.
                Text("In some places everyone has to agree first.")
                    .font(.look(.help))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .uiProbe("meeting.reminder.line", item: "consent")
                HStack(spacing: DesignScale.s) {
                    Text("Record")
                    LookPopUp(String(localized: "Record"), selection: $controller.selection, groups: [
                        controller.choices.map { .init($0.name, Optional($0.bundleID)) },
                        [.init(String(localized: "Only my microphone"), String?.none)],
                    ])
                    .fixedSize()
                    // Before macOS 14.2 "Only my microphone" is the only choice; why, it says here and in the bar (#225).
                    .modifier(HelpIfAny(text: controller.canTapApps ? nil : AppAudioTapError.unsupportedSystem.localizedDescription))
                }
                if controller.canTapApps, SpeakerSeparator.isSupported, controller.selection != nil {
                    MeetingSpeakersToggle(controller: controller, separator: controller.speakers)
                }
                if let error = controller.startError {
                    Text(error)
                        .font(.look(.help))
                        .foregroundStyle(.look(.danger))
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Spacer()
                    Button("Cancel") { controller.cancel() }
                        .keyboardShortcut(.cancelAction)
                    Button("Start recording") { controller.start() }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.look(.main))
                }
                .padding(.top, 4)
            }
            .frame(width: 380, alignment: .leading)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .modifier(MeetingGlass(shape: RoundedRectangle(cornerRadius: 20)))
    }
}

/// The reminder's switch for telling the others apart (#112, part 3, D-83). Its caption says the model is
/// downloaded once before it is, which makes turning it on the confirmation; once the model is there it has none (#225).
struct MeetingSpeakersToggle: View {
    @ObservedObject var controller: MeetingController
    @ObservedObject var separator: SpeakerSeparator
    @ObservedObject private var settings: AppSettings

    init(controller: MeetingController, separator: SpeakerSeparator) {
        self.controller = controller
        self.separator = separator
        settings = controller.settingsForViews
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Toggle("Tell the other speakers apart", isOn: Binding(
                get: { settings.meetingSpeakers }, set: { controller.setSpeakers($0) }))
            if let caption {
                Text(caption)
                    .font(.look(.help))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .uiProbeValue("meeting.speakers.caption", value: caption ?? "")
    }

    private var caption: String? {
        switch separator.state {
        case .notDownloaded:
            String(localized: "Downloads a speaker model once (about 35 MB). After the meeting, the others are labeled Speaker 1, Speaker 2 and so on.")
        case .downloading:
            String(localized: "Downloading the speaker model…")
        case .ready:
            nil
        case .failed:
            String(localized: "The speaker model could not be downloaded. Murmeli tries again with the next meeting.")
        }
    }
}

/// The bar while a meeting records: the marmot on a neutral circle (never red), the clock, the waveform, pause and
/// stop; after Stop, saving and then the saved file.
struct MeetingSessionBar: View {
    @ObservedObject var session: MeetingSession
    @ObservedObject var controller: MeetingController

    var body: some View {
        VStack(spacing: 8) {
            // As high as the dictation pill (#265): 30 pt circles with 7 pt around them, 44 pt in all; a longer message
            // makes it taller rather than being cut.
            HStack(spacing: 10) {
                MarmotFigure()
                    .frame(width: 20, height: 22)
                    .frame(width: MeetingBarLayout.circle, height: MeetingBarLayout.circle)
                    .background(Color.secondary.opacity(0.16), in: Circle())
                content
            }
            .padding(.leading, 7)
            .padding(.trailing, 10)
            .padding(.vertical, (MeetingBarLayout.capsule - MeetingBarLayout.circle) / 2)
            .frame(minHeight: MeetingBarLayout.capsule)
            // Measured in the bar's own space, so every view of it (also an off-screen one for a size) reports the same.
            .uiProbeFrame("meeting.capsule", item: "", in: .named(MeetingBarLayout.space))
            .modifier(MeetingGlass(shape: Capsule()))
            if controller.naming {
                MeetingNamesCard(session: session, controller: controller)
            }
            ForEach(session.notices, id: \.self) { notice in
                MeetingNoticeView(notice: notice, controller: controller)
            }
        }
        .fixedSize()
    }

    @ViewBuilder
    private var content: some View {
        switch session.phase {
        case .recording, .paused:
            Text(MeetingTranscript.clock(session.elapsed))
                .font(.system(size: 14, weight: .semibold).monospacedDigit())
                .accessibilityLabel(Text("Recording time"))
            MeetingWave(meter: session.meter, still: session.phase == .paused, tick: session.elapsed)
                .frame(width: 110, height: 26)
            if session.phase == .paused {
                roundButton("play.fill", label: "Resume") { session.resume() }
            } else {
                roundButton("pause.fill", label: "Pause") { session.pause() }
            }
            // The design system's state-recording red marks Stop only; the marmot stays neutral.
            roundButton("stop.fill", label: "Stop", tint: OverlayPalette.recording) { session.stop() }
        case .finishing:
            ProgressView().controlSize(.small)
            Text(session.separating ? "Telling the speakers apart…" : "Saving the transcript…")
                .font(.look(.rowLabel))
        case .finished(let url):
            if url == nil {
                // Why nothing was saved (#262, D-133), wrapped like a failure so no translation widens the bar.
                WrapWidth(maxWidth: 280) {
                    Text(emptyText).font(.look(.rowLabel)).fixedSize(horizontal: false, vertical: true)
                }
                if session.emptyReason == .noMicrophoneSound {
                    Button("Open System Settings") { controller.openSoundInput() }.fixedSize()
                }
            } else {
                Text("Transcript saved in Meetings.").font(.look(.rowLabel))
            }
            if url != nil {
                if !session.speakers.isEmpty, !controller.naming {
                    Button("Name speakers…") { controller.startNaming() }
                }
                Button("Open") { controller.openFile() }
            }
            roundButton("xmark", label: "Close") { controller.close() }
        case .failed(let message):
            WrapWidth(maxWidth: 280) {
                Text(message).font(.look(.help)).fixedSize(horizontal: false, vertical: true)
            }
            // Nothing to save or copy when the speech model made nothing of the meeting.
            if session.hasUnsavedTranscript {
                VStack(spacing: 6) {
                    Button("Save again") { Task { await controller.saveAgain() } }
                        .buttonStyle(.look(.main))
                        .uiProbe("meeting.saveAgain")
                    Button("Copy transcript") { controller.copyTranscript() }
                }
            }
            roundButton("xmark", label: "Close") { controller.close() }
        }
    }

    private var emptyText: LocalizedStringKey {
        switch session.emptyReason {
        case .nothingSaid: "Nothing was said."
        case .noMicrophoneSound: "Your microphone sent no sound."
        case .noWords: "Sound was heard, but no words could be made out."
        }
    }

    private func roundButton(_ symbol: String, label: LocalizedStringKey, tint: Color? = nil,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(tint == nil ? Color.primary : Color.white)
                .frame(width: MeetingBarLayout.circle, height: MeetingBarLayout.circle)
                .background(Circle().fill(tint ?? Color.secondary.opacity(0.18)))
                .contentShape(Circle())
        }
        .buttonStyle(.look(.plain))
        .accessibilityLabel(Text(label))
        .help(Text(label))
    }
}

/// The speakers' names after a meeting: a field per speaker, Save writes them into the transcript (#112, part 3).
struct MeetingNamesCard: View {
    @ObservedObject var session: MeetingSession
    @ObservedObject var controller: MeetingController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Who spoke?").font(.look(.section))
            ForEach(session.speakers, id: \.self) { number in
                TextField(String(localized: "Speaker \(number)"), text: Binding(
                    get: { controller.typedNames[number] ?? "" },
                    set: { controller.typedNames[number] = $0 }),
                    prompt: Text(verbatim: ""))
                .lookPrompt(Text("Speaker \(number)"), isEmpty: (controller.typedNames[number] ?? "").isEmpty)
                .lookField()
                .frame(width: 240)
            }
            HStack {
                Spacer()
                Button("Cancel") { controller.cancelNaming() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { controller.saveNames() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.look(.main))
            }
        }
        .padding(14)
        .modifier(MeetingGlass(shape: RoundedRectangle(cornerRadius: 16)))
    }
}

/// A line under the bar: only the microphone, the app quit, no sound from the app or the microphone, or why it stopped.
struct MeetingNoticeView: View {
    let notice: MeetingSession.Notice
    @ObservedObject var controller: MeetingController

    var body: some View {
        // The button goes below the text, so neither is cut in a longer language (#262).
        WrapWidth(maxWidth: 340) {
        VStack(alignment: .leading, spacing: 8) {
            Text(text).font(.look(.help)).fixedSize(horizontal: false, vertical: true)
            if case .noAppSound = notice {
                Button("Open System Settings") { controller.openSoundPermission() }
            } else if notice == .noMicrophoneSound {
                Button("Open System Settings") { controller.openSoundInput() }
            } else if case .askStop = notice {
                // No keyboard shortcut: the keys stay with the call app (#264, AC7).
                HStack(spacing: 8) {
                    Button("Stop") { controller.stopFromQuestion() }
                        .uiProbe("meeting.ask.stop")
                    Button("Keep recording") { controller.keepRecording() }
                        .uiProbe("meeting.ask.keep")
                }
            }
        }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .modifier(MeetingGlass(shape: RoundedRectangle(cornerRadius: 14)))
    }

    private var text: String { Self.text(for: notice) }

    /// The notice's text, also for VoiceOver's announcement of the question (#264).
    static func text(for notice: MeetingSession.Notice) -> String {
        switch notice {
        case .microphoneOnly(let reason): reason
        case .appQuit(let app):
            String(localized: "\(app) quit, so its sound is no longer recorded. Your microphone still is.")
        case .noAppSound(let app):
            String(localized: "No sound from \(app) yet. If the call is running, allow Murmeli under Privacy & Security → Screen & System Audio Recording.")
        case .noMicrophoneSound:
            String(localized: "Your microphone sends no sound. Check its input in System Settings.")
        case .microphoneDown:
            String(localized: "Your microphone went away, so your side isn't recorded right now. Murmeli keeps trying.")
        case .appSoundDown(let app):
            String(localized: "The sound of \(app) can't be recorded right now. Murmeli keeps trying.")
        case .notResumed(let reason):
            String(localized: "The meeting stays paused. \(reason)")
        case .stopped(.limit):
            String(localized: "The meeting reached two hours, so it stopped and was saved.")
        case .stopped(.screenLocked):
            String(localized: "The screen locked, so the meeting stopped and was saved.")
        case .stopped(.callEnded), .stopped(.appQuit):
            String(localized: "The call ended, so the meeting stopped and was saved.")
        case .stopped(.unanswered):
            String(localized: "Nobody answered, so the meeting stopped and was saved.")
        case .appQuitStopped(let app):
            String(localized: "\(app) quit, so the meeting stopped and was saved.")
        case .askStop(.muted):
            String(localized: "The call seems to be over. Stop recording?")
        case .askStop(.silence):
            String(localized: "It has been quiet for a while. Stop recording?")
        case .piecesFailed:
            String(localized: "Part of the meeting could not be transcribed. Recording goes on.")
        case .notSaved:
            String(localized: "The transcript can't be saved in the notes folder right now. Murmeli keeps trying.")
        case .speakersFailed:
            String(localized: "The other speakers could not be told apart, so they stay Others.")
        case .namesNotSaved:
            String(localized: "The names were not saved: the note changed since, or it can't be written. Rename the speakers in the note instead.")
        case .stopped(.user): ""
        }
    }
}

/// The dictation pill's listening wave from the meeting's level, as smooth as while dictating (#274): redrawn up to 60 times a
/// second while recording, at rest and dimmed while paused. With Reduce Motion it doesn't move by itself: it shows the level
/// at each tick of the bar's clock (`tick`, twice a second), as the bars did before.
struct MeetingWave: View {
    let meter: LevelMeter
    let still: Bool
    /// The bar's clock; a new value redraws the wave, which is all that redraws it with Reduce Motion.
    let tick: Double
    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: still || reduceMotion)) { timeline in
            Waveform(time: reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate,
                     history: still ? [CGFloat](repeating: 0, count: LevelMeter.historyLength) : meter.history,
                     phase: .listening)
        }
        .opacity(still ? 0.5 : 1)
        .accessibilityHidden(true)
    }
}

/// A help text only when there is one: an empty one would still reach VoiceOver.
private struct HelpIfAny: ViewModifier {
    let text: String?

    func body(content: Content) -> some View {
        if let text { content.help(Text(verbatim: text)) } else { content }
    }
}
