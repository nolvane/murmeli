import AppKit
import AVFoundation
import Carbon
import MurmeliKit

/// Reads the selected text of the front app aloud with macOS's own voices (#132, D-72).
///
/// The selection comes from Accessibility; an app that exposes none (Electron) gets a copy with ⌘C, after which the
/// clipboard holds what it held before, and a copy a password manager marked as concealed is never read or put back.
/// The text stays in memory while it is read: never logged, stored, written to disk or sent. Logs hold counts only.
@MainActor
final class SelectionSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private(set) var isReading = false
    /// The utterance being read, so a late callback of a stopped one is ignored.
    private var current: AVSpeechUtterance?
    /// The installed voices, read off the main thread: the first read is slow (D-31). Read again after macOS adds or
    /// removes a voice (#202), so a voice downloaded through Get voices… reads without a restart.
    private var voices: [ReadAloud.Voice]?
    /// Called when the reading ends by itself or is stopped.
    var onEnd: (() -> Void)?
    private var voicesObserver: NSObjectProtocol?

    override init() {
        super.init()
        synthesizer.delegate = self
        voicesObserver = NotificationCenter.default.addObserver(
            forName: AVSpeechSynthesizer.availableVoicesDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.voices = nil }
        }
    }

    /// The voice's language for `text`, worked out off the main thread (D-31).
    func voiceLanguage(for text: String) async -> String? {
        let known = voices
        let region = Locale.current.region?.identifier
        let (all, language) = await Task.detached { () -> ([ReadAloud.Voice], String?) in
            let all = known ?? Self.installedVoices()
            return (all, ReadAloud.voiceLanguage(for: text, voiceLanguages: Array(Set(all.map(\.language))),
                                                 preferredRegions: region.map { [$0] } ?? []))
        }.value
        voices = all
        return language
    }

    /// The installed voices as the pick and the settings need them. Blocks: call it off the main thread (D-31).
    nonisolated static func installedVoices() -> [ReadAloud.Voice] {
        AVSpeechSynthesisVoice.speechVoices().map { voice in
            ReadAloud.Voice(identifier: voice.identifier, name: voice.name, language: voice.language,
                            quality: voice.quality.rawValue, isNovelty: voice.voiceTraits.contains(.isNoveltyVoice))
        }
    }

    /// The text to read from the front app, or why not.
    func selection() async -> Result<String, ReadAloud.Refusal> {
        let front = NSWorkspace.shared.frontmostApplication
        let bundleID = front?.bundleIdentifier
        let own = Bundle.main.bundleIdentifier
        // The protected cases first, before anything is read or copied (AC11): the app by its name, then the field.
        func refusal(secureField: Bool) -> ReadAloud.Refusal? {
            guard case .failure(let why) = ReadAloud.check(selection: nil, bundleID: bundleID, ownBundleID: own,
                                                           secureField: secureField), why != .nothingSelected else { return nil }
            return why
        }
        if let why = refusal(secureField: false) { return .failure(why) }
        let secure = await Task.detached {
            if let pid = front?.processIdentifier { _ = AccessibilityReader.requestAccessibilityOnce(of: pid) }
            return AccessibilityReader.secureFieldHasFocus()
        }.value
        if let why = refusal(secureField: secure) { return .failure(why) }
        let selected = await Task.detached { Self.selectedText() }.value
        let checked = ReadAloud.check(selection: selected, bundleID: bundleID, ownBundleID: own, secureField: secure)
        // Only an app that exposes no selection at all gets ⌘C (AC4, AC5); one that says "nothing selected" doesn't,
        // since some editors copy the whole line then.
        if selected == nil, case .failure(.nothingSelected) = checked {
            return await copiedSelection(bundleID: bundleID, ownBundleID: own)
        }
        return checked
    }

    /// - Parameters:
    ///   - language: from `voiceLanguage(for:)`; nil reads with the system's default voice.
    ///   - chosen: the voice chosen per language in Settings (#202, D-104); the most natural installed one otherwise.
    ///   - rate: the speed from Settings.
    func speak(_ text: String, language: String?, chosen: [String: String] = [:], rate: Double = ReadAloud.defaultRate) {
        VoicePreview.shared.stop()
        let utterance = AVSpeechUtterance(string: text)
        let region = Locale.current.region?.identifier
        let voice = ReadAloud.voice(for: language, chosen: chosen, voices: voices ?? [],
                                    preferredRegions: region.map { [$0] } ?? [])
        // A voice removed since the list was read gives nil: then a voice of the text's language reads, never the
        // system's default in another language (#202).
        utterance.voice = voice.flatMap { AVSpeechSynthesisVoice(identifier: $0.identifier) }
            ?? language.flatMap { AVSpeechSynthesisVoice(language: $0) }
        utterance.rate = Float(ReadAloud.clampedRate(rate))
        #if MURMELI_TEST_HOOKS
        // The end-to-end check reads silently (#132).
        if TestSession.isRunning { utterance.volume = 0 }
        #endif
        isReading = true
        current = utterance
        synthesizer.speak(utterance)
        // Counts, the voice and the speed only, never the text (#202, D-104).
        Log.app.info("Reading aloud: \(text.count) characters, voice \(voice?.identifier ?? "default", privacy: .public), rate \(utterance.rate)")
    }

    #if MURMELI_TOOLS
    /// As if a text were being read, for `demo check`: silent.
    func readForCheck() { isReading = true }
    #endif

    func stop() {
        guard isReading else { return }
        isReading = false
        current = nil
        synthesizer.stopSpeaking(at: .immediate)
        onEnd?()
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.ended(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.ended(id) }
    }

    /// The end of the utterance being read; a stopped earlier one's late callback changes nothing.
    private func ended(_ utterance: ObjectIdentifier) {
        guard isReading, let current, ObjectIdentifier(current) == utterance else { return }
        isReading = false
        self.current = nil
        onEnd?()
    }

    // MARK: - The selection

    /// The focused element's selected text through Accessibility, nil when the app exposes none. Blocks.
    nonisolated static func selectedText() -> String? {
        guard AXIsProcessTrusted(), let element = AccessibilityReader.focusedElement(timeout: 0.2) else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }

    /// The selection copied with ⌘C, the clipboard put back afterwards; a concealed clipboard is not put back, and a
    /// concealed copy is not read.
    private func copiedSelection(bundleID: String?, ownBundleID: String?) async -> Result<String, ReadAloud.Refusal> {
        let pasteboard = NSPasteboard.general
        let before = pasteboard.changeCount
        let original = pasteboard.pasteboardItems ?? []
        let originalTypes = original.map { $0.types.map(\.rawValue) }
        // A clipboard holding a file promise would have to fetch the file to be put back: no copy then.
        if originalTypes.joined().contains(where: { $0.localizedCaseInsensitiveContains("promise") }) {
            return .failure(.nothingSelected)
        }
        let saved: [NSPasteboardItem] = original.map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
        Self.postCommandC()
        // Up to 0.4 s for the app to copy.
        for _ in 0..<20 where pasteboard.changeCount == before {
            try? await Task.sleep(for: .milliseconds(20))
        }
        guard pasteboard.changeCount != before else { return .failure(.nothingSelected) }
        // The app may clear the clipboard first and fill it a moment later.
        for _ in 0..<5 where pasteboard.string(forType: .string) == nil {
            try? await Task.sleep(for: .milliseconds(20))
        }
        let copiedTypes = (pasteboard.pasteboardItems ?? []).map { $0.types.map(\.rawValue) }
        let copied = ReadAloud.mayUseCopy(itemTypes: copiedTypes) ? pasteboard.string(forType: .string) : nil
        // Put back what was there, never a concealed item (ClipboardRestore).
        pasteboard.clearContents()
        if ReadAloud.mayUseCopy(itemTypes: originalTypes), !saved.isEmpty {
            pasteboard.writeObjects(saved)
        }
        guard ReadAloud.mayUseCopy(itemTypes: copiedTypes) else { return .failure(.concealed) }
        return ReadAloud.check(selection: copied, bundleID: bundleID, ownBundleID: ownBundleID, secureField: false)
    }

    private static func postCommandC() {
        let keyCode = CGKeyCode(KeyNames.keyCode(for: "c", fallback: UInt16(kVK_ANSI_C)))
        let source = CGEventSource(stateID: .combinedSessionState)
        // Ignore modifiers still held from the shortcut (⌥⇧S).
        source?.setLocalEventsFilterDuringSuppressionState(
            [.permitLocalMouseEvents, .permitSystemDefinedEvents], state: .eventSuppressionStateSuppressionInterval)
        let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cgAnnotatedSessionEventTap)
        up?.post(tap: .cgAnnotatedSessionEventTap)
    }
}

/// Plays a short sample of a voice from Settings (#202, D-104). Its own synthesizer, so a sample never ends a reading's
/// bookkeeping; a reading, a dictation or another sample stops it.
@MainActor
final class VoicePreview: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = VoicePreview()
    private let synthesizer = AVSpeechSynthesizer()
    /// The voice whose sample is playing.
    @Published private(set) var playing: String?
    /// The sample's utterance, so a late callback of an earlier one is ignored.
    private var current: AVSpeechUtterance?
    /// Called before a sample plays: stops a reading, so two voices never speak at once.
    var willPlay: (() -> Void)?

    override private init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Plays `voice`'s sample, or stops it when it is the one playing.
    func toggle(_ voice: ReadAloud.Voice, rate: Double) {
        if playing == voice.identifier {
            stop()
            return
        }
        willPlay?()
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: ReadAloud.sample(for: voice.baseLanguage))
        utterance.voice = AVSpeechSynthesisVoice(identifier: voice.identifier)
        utterance.rate = Float(ReadAloud.clampedRate(rate))
        #if MURMELI_TEST_HOOKS
        if TestSession.isRunning { utterance.volume = 0 }
        #endif
        playing = voice.identifier
        current = utterance
        synthesizer.speak(utterance)
        Log.app.info("Voice sample: \(voice.identifier, privacy: .public)")
    }

    func stop() {
        guard playing != nil else { return }
        playing = nil
        current = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard self.current === utterance else { return }
            self.current = nil
            self.playing = nil
        }
    }
}
