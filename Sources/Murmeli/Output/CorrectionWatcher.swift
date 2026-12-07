import AppKit
import ApplicationServices
import MurmeliKit

/// The text around the cursor of the field a dictation goes into, read before the paste for words from
/// corrections (#77, D-41). Held in memory for one watch only, never logged or written.
struct FieldSnapshot: @unchecked Sendable {
    let element: AXUIElement
    let processID: pid_t
    /// Where `text` starts in the field, in UTF-16 units.
    let windowStart: Int
    let text: String
    /// The selection the paste replaces, in field offsets.
    let selection: CFRange
    /// The field's length before the paste.
    let count: Int

    /// Characters read on each side of the cursor: enough for the dictation's context, never the whole document.
    static let margin = 1500

    /// Reads the focused field. Blocks; call it off the main thread. `nil` for a secure field or a field that
    /// doesn't tell its text.
    static func read(_ element: AXUIElement, processID: pid_t) -> FieldSnapshot? {
        var role: CFTypeRef?, subrole: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
        guard !ScreenTextPolicy.isSecure(role: role as? String, subrole: subrole as? String),
              let selection = selection(of: element), let count = count(of: element)
        else { return nil }
        let start = max(0, selection.location - margin)
        let end = min(count, selection.location + selection.length + margin)
        guard end >= start, let text = string(of: element, from: start, length: end - start) else { return nil }
        return FieldSnapshot(element: element, processID: processID, windowStart: start, text: text,
                             selection: selection, count: count)
    }

    static func selection(of element: AXUIElement) -> CFRange? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID()
        else { return nil }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range), range.location >= 0 else { return nil }
        return range
    }

    static func count(of element: AXUIElement) -> Int? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXNumberOfCharactersAttribute as CFString, &value) == .success
        else { return nil }
        return value as? Int
    }

    static func string(of element: AXUIElement, from start: Int, length: Int) -> String? {
        guard length > 0 else { return "" }
        var range = CFRange(location: start, length: length)
        guard let rangeValue = AXValueCreate(.cfRange, &range) else { return nil }
        var text: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element, kAXStringForRangeParameterizedAttribute as CFString, rangeValue, &text) == .success
        else { return nil }
        return text as? String
    }
}

/// Watches the field a dictation went into until you leave it, leave the app, start the next dictation or
/// 60 s pass, then reads the same stretch once more and looks for a hand correction (D-41). One watch at a
/// time; everything it read is dropped when it ends. Never on the main thread except the result.
@MainActor
final class CorrectionWatcher {
    nonisolated static let longest: TimeInterval = 60

    private var task: Task<Void, Never>?
    private var finishNow: (@Sendable () -> Void)?
    private var watchCount = 0

    /// Starts watching after a paste. `pasted` is the text as pasted, `dictated` the transcript before rewriting.
    func watch(_ snapshot: FieldSnapshot, pasted: String, dictated: String,
               found: @escaping @MainActor (CorrectionPair) -> Void) {
        stop()
        watchCount += 1
        let id = watchCount
        let signal = FinishSignal()
        finishNow = { signal.fire() }
        task = Task { [weak self] in
            let pair = await Task.detached {
                await Self.run(snapshot, pasted: pasted, dictated: dictated, signal: signal)
            }.value
            // A later watch replaced this one meanwhile: its result is dropped with it.
            guard let self, self.watchCount == id else { return }
            self.task = nil
            self.finishNow = nil
            if let pair { found(pair) }
        }
    }

    /// The next dictation starts: the field is read now, as if you left it.
    func finish() {
        finishNow?()
    }

    /// Ends the watch without reading (the setting was turned off).
    func stop() {
        watchCount += 1
        task?.cancel()
        task = nil
        finishNow = nil
    }

    private nonisolated static func run(_ snapshot: FieldSnapshot, pasted: String, dictated: String,
                                        signal: FinishSignal) async -> CorrectionPair? {
        let field = snapshot.element
        AXUIElementSetMessagingTimeout(field, 0.1)
        let replaced = Int(snapshot.selection.length)
        let pastedLength = pasted.utf16.count
        let expectedCount = snapshot.count - replaced + pastedLength
        // The dictation mostly gone (a chat app sent and emptied the field): nothing to compare.
        let emptied = { (count: Int) in count < snapshot.count - replaced + pastedLength / 2 }

        let started = Date()
        while !Task.isCancelled, !signal.fired, Date().timeIntervalSince(started) < longest {
            // Short steps, so the next dictation's start is answered before its paste.
            for _ in 0..<4 where !signal.fired && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(250)) }
            if signal.fired || Task.isCancelled { break }
            guard let count = FieldSnapshot.count(of: field), !emptied(count) else { return nil }
            let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let focused = AccessibilityReader.focusedElement()
            if front != snapshot.processID || focused.map({ !CFEqual($0, field) }) ?? true { break }
        }
        guard !Task.isCancelled, let count = FieldSnapshot.count(of: field), !emptied(count) else { return nil }

        // The same stretch as before the paste, grown by what you typed since.
        let local = snapshot.selection.location - snapshot.windowStart
        let before = snapshot.text.utf16
        guard local >= 0, local + replaced <= before.count else { return nil }
        let head = String(before.prefix(local)) ?? ""
        let tail = String(before.dropFirst(local + replaced)) ?? ""
        let expected = head + pasted + tail
        let grown = max(0, count - expectedCount)
        let length = min(count - snapshot.windowStart, expected.utf16.count + grown)
        guard length > 0, let actual = FieldSnapshot.string(of: field, from: snapshot.windowStart, length: length)
        else { return nil }
        let start = head.utf16.count
        return CorrectionDetector.detect(expected: expected, actual: actual, pasted: start..<(start + pastedLength),
                                         dictated: dictated)
    }
}

/// Set once from the main actor, read by the watch.
private final class FinishSignal: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var fired: Bool { lock.withLock { value } }
    func fire() { lock.withLock { value = true } }
}
