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
    /// Called when the reading ends by itself or is stopped.
    var onEnd: (() -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// The text to read from the front app, or why not.
    func selection() async -> Result<String, ReadAloud.Refusal> {
        let front = NSWorkspace.shared.frontmostApplication
        let bundleID = front?.bundleIdentifier
        let own = Bundle.main.bundleIdentifier
        // The protected cases first, before anything is read or copied (AC11).
        let (secure, selected) = await Task.detached { () -> (Bool, String?) in
            if let pid = front?.processIdentifier { _ = AccessibilityReader.requestAccessibilityOnce(of: pid) }
            return (AccessibilityReader.secureFieldHasFocus(), Self.selectedText())
        }.value
        let checked = ReadAloud.check(selection: selected, bundleID: bundleID, ownBundleID: own, secureField: secure)
        if case .failure(.nothingSelected) = checked {
            // An app that exposes no selection: copy it, and put the clipboard back (AC4, AC5).
            return await copiedSelection(bundleID: bundleID, ownBundleID: own)
        }
        return checked
    }

    func speak(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        let installed = Array(Set(AVSpeechSynthesisVoice.speechVoices().map(\.language)))
        let region = Locale.current.region?.identifier
        if let language = ReadAloud.voiceLanguage(for: text, voiceLanguages: installed,
                                                  preferredRegions: region.map { [$0] } ?? []) {
            utterance.voice = AVSpeechSynthesisVoice(language: language)
        }
        isReading = true
        synthesizer.speak(utterance)
        Log.app.info("Reading aloud: \(text.count) characters")
    }

    func stop() {
        guard isReading else { return }
        isReading = false
        synthesizer.stopSpeaking(at: .immediate)
        onEnd?()
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.ended() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.ended() }
    }

    private func ended() {
        guard isReading, !synthesizer.isSpeaking else { return }
        isReading = false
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
