import AppKit
import MurmeliKit
import SwiftUI

extension DemoCheck {
    /// A click on the pill stops a recording (#230, D-124): the panel takes the mouse only on the pill's capsule and only
    /// while it shows, the listening pill turns its microphone into a stop square under the pointer, a click through the
    /// panel stops once (also a double click), any other pill takes the click and does nothing, the pill that was clicked
    /// keeps taking clicks for a double click's time after it hides. The pointer is put in by the check: the real one is never on
    /// the stage. That the app in front keeps the focus, that no click reaches it, and VoiceOver's "Stop dictation" button
    /// (SwiftUI shows its elements only to a real assistive app) are for `scripts/test-dictation.sh`, from another app.
    static func checkPillClick() async {
        let overlay = OverlayController()
        DemoMode.keepAlive.append(overlay)
        var pointer = NSPoint(x: -100_000, y: -100_000)
        overlay.pointer = { pointer }
        var stops = 0
        overlay.model.onStop = {
            stops += 1
            // As the dictation does: the recording ends and the pill shows the transcription.
            overlay.showTranscribing()
        }
        defer { overlay.hide() }

        overlay.showListening()
        _ = await waitUntil { overlay.pillOnScreen != nil }
        await pause(0.6)
        guard let panel = overlay.panel, let pill = overlay.pillOnScreen else {
            fail("overlay", "pill click", "no pill to click")
            return
        }
        if let stage = WindowStage.area, !stage.contains(panel.frame) {
            fail("overlay", "pill click", "the pill's panel is not on the check's stage: \(panel.frame)")
        }
        let center = NSPoint(x: pill.midX, y: pill.midY)

        // AC6: away from the pill, beside its round end and above it (where the live text goes), every click goes through.
        for (place, point) in [("away from it", NSPoint(x: pill.minX - 40, y: pill.midY)),
                               ("in the corner beside its round end", NSPoint(x: pill.minX + 1.5, y: pill.minY + 1.5)),
                               ("above it", NSPoint(x: pill.midX, y: pill.maxY + 12))] {
            pointer = point
            await pause(0.12)
            if !panel.ignoresMouseEvents { fail("overlay", "pill click", "the panel takes the mouse with the pointer \(place)") }
            if overlay.model.pointerOver { fail("overlay", "pill click", "the stop square shows with the pointer \(place)") }
        }

        // AC7: on the listening pill, the panel takes the mouse and the microphone becomes a stop square.
        pointer = center
        await pause(0.12)
        if panel.ignoresMouseEvents { fail("overlay", "pill click", "the listening pill lets the mouse through") }
        if !overlay.model.pointerOver { fail("overlay", "pill click", "no stop square with the pointer on the listening pill") }

        // AC1, AC5: a click through the panel stops once; the second click of a double click stops nothing more.
        click(panel, at: center, count: 1)
        click(panel, at: center, count: 2)
        await pause(0.12)
        if stops != 1 { fail("overlay", "pill click", "a double click on the listening pill stopped \(stops) times, expected once") }
        if overlay.model.pointerOver { fail("overlay", "pill click", "the stop square stays on the transcribing pill") }
        if panel.ignoresMouseEvents { fail("overlay", "pill click", "the transcribing pill lets a click through") }

        // AC5: the pill hidden at once (a recording too short to transcribe) still takes the double click's second click.
        overlay.hide()
        await pause(0.05)
        pointer = center
        await pause(0.08)
        if panel.ignoresMouseEvents || !panel.isVisible {
            fail("overlay", "pill click", "the second click of a double click would reach the app below once the pill hid")
        }
        click(panel, at: center, count: 2)
        if stops != 1 { fail("overlay", "pill click", "a click after the pill hid stopped again") }
        // After a double click's time the panel goes, and with it every click is the app's again.
        _ = await waitUntil(timeout: NSEvent.doubleClickInterval + 2) { !panel.isVisible }
        await pause(0.1)
        if panel.isVisible || !panel.ignoresMouseEvents {
            fail("overlay", "pill click", "the panel still takes the mouse \(NSEvent.doubleClickInterval) s after the pill hid")
        }

        // AC5: a message (and reading aloud) takes a click on its pill and does nothing; no stop square.
        overlay.showMessage("Message", duration: 10)
        _ = await waitUntil { overlay.pillOnScreen != nil }
        await pause(0.5)
        if let message = overlay.pillOnScreen {
            pointer = NSPoint(x: message.midX, y: message.midY)
            await pause(0.12)
            if overlay.model.pointerOver { fail("overlay", "pill click", "a message shows the stop square") }
            click(panel, at: pointer, count: 1)
            if stops != 1 { fail("overlay", "pill click", "a click on a message stopped something") }
        }

        // A voice note listens with its own symbol, and the same stop square under the pointer.
        overlay.showListening(note: true)
        await pause(0.5)
        if let note = overlay.pillOnScreen {
            pointer = NSPoint(x: note.midX, y: note.midY)
            await pause(0.12)
            if !overlay.model.pointerOver { fail("overlay", "pill click", "no stop square on a voice note's pill") }
            // AC3: a click stops a voice note as it stops a dictation.
            click(panel, at: pointer, count: 1)
            if stops != 2 { fail("overlay", "pill click", "a click on a voice note's pill did not stop it") }
        }
    }

    /// A left click as macOS delivers it to the panel, at a point on the screen.
    private static func click(_ window: NSWindow, at point: NSPoint, count: Int) {
        let inWindow = window.convertPoint(fromScreen: point)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: type, location: inWindow, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count,
                                                 pressure: type == .leftMouseDown ? 1 : 0) else { continue }
            window.sendEvent(event)
        }
    }
}
