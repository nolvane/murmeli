#if MURMELI_TOOLS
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
        // The real button is never pressed during the check; the drag check presses its own.
        var buttonDown = false
        overlay.leftButtonDown = { buttonDown }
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

        // D-156: a quick click that a busy Mac delivers late: the button is up again before the release arrives; it still stops.
        let stopsBefore = stops
        overlay.showListening()
        await pause(0.5)
        if let late = overlay.pillOnScreen {
            pointer = NSPoint(x: late.midX, y: late.midY)
            await pause(0.12)
            send(panel, .leftMouseDown, at: pointer)
            await pause(0.12)
            send(panel, .leftMouseUp, at: pointer)
            if stops != stopsBefore + 1 { fail("overlay", "pill click", "a click whose release arrived late stopped \(stops - stopsBefore) times") }
        } else { fail("overlay", "pill click", "no pill for the late release") }

        await checkPillDrag(overlay, panel: panel, pointer: { pointer = $0 }, button: { buttonDown = $0 }, stops: { stops })
    }

    /// #263 (D-136): a drag moves the pill and snaps it to the nearest of four places, stores it, never stops the
    /// recording; a move under the threshold is still a click; the pill doesn't hide while held; at the top it stays
    /// below the meeting bar; the panel never takes the keys.
    private static func checkPillDrag(_ overlay: OverlayController, panel: PillPanel, pointer: (NSPoint) -> Void,
                                      button: (Bool) -> Void, stops: () -> Int) async {
        guard let stage = WindowStage.area else { return }
        var chosen: [PillPlace] = []
        overlay.onPlaceChosen = { chosen.append($0) }
        defer {
            overlay.place = .bottom
            overlay.onPlaceChosen = { _ in }
            overlay.meetingBar = { nil }
        }
        overlay.showListening()
        await pause(0.5)
        if abs(panel.frame.minY - (stage.minY + PillPlace.inset)) > 1 || abs(panel.frame.midX - stage.midX) > 1 {
            fail("overlay", "pill places", "the pill isn't at the bottom centre by default: \(panel.frame) in \(stage)")
        }
        let before = stops()
        for (place, target) in [(PillPlace.top, NSPoint(x: stage.midX + 30, y: stage.maxY - 40)),
                                (.left, NSPoint(x: stage.minX + 40, y: stage.midY - 20)),
                                (.right, NSPoint(x: stage.maxX - 30, y: stage.midY + 50)),
                                (.bottom, NSPoint(x: stage.midX - 60, y: stage.minY + 30))] {
            guard let pill = overlay.pillOnScreen else { return fail("overlay", "pill places", "no pill before the drag to \(place)") }
            let start = NSPoint(x: pill.midX, y: pill.midY)
            pointer(start)
            await pause(0.1)
            drag(panel, from: start, to: target)
            if panel.isKeyWindow { fail("overlay", "pill places", "the panel took the keys while dragged") }
            await pause(0.5)
            // #273 (D-140): upright at the left and right, lying at the top and bottom, turned as it snapped.
            if let shape = overlay.pillOnScreen {
                let upright = place == .left || place == .right
                if upright != (shape.height > shape.width) || (upright && abs(shape.width - 44) > 1) {
                    fail("overlay", "pill places", "at \(place) the pill is \(Int(shape.width)) × \(Int(shape.height)) pt")
                }
                if upright {
                    // A click just beside the rounded top end goes through; one in the middle is the pill's.
                    if overlay.pillContains(NSPoint(x: shape.minX + 1.5, y: shape.maxY - 1.5)) {
                        fail("overlay", "pill places", "the upright pill takes a click beside its rounded end")
                    }
                    if !overlay.pillContains(NSPoint(x: shape.midX, y: shape.midY)) {
                        fail("overlay", "pill places", "the upright pill doesn't take a click on itself")
                    }
                }
            }
            if chosen.last != place || overlay.place != place {
                fail("overlay", "pill places", "a drag to \(target) chose \(chosen.last.map { "\($0)" } ?? "nothing"), expected \(place)")
            }
            let expected = place.panelOrigin(panel: panel.frame.size, in: stage)
            if abs(panel.frame.minX - expected.x) > 1 || abs(panel.frame.minY - expected.y) > 1 {
                fail("overlay", "pill places", "after a drag to \(place) the panel is at \(panel.frame.origin), expected \(expected)")
            }
        }
        if stops() != before { fail("overlay", "pill places", "a drag stopped the recording") }
        // A move under the threshold is a click: it stops.
        if let pill = overlay.pillOnScreen {
            let start = NSPoint(x: pill.midX, y: pill.midY)
            pointer(start)
            await pause(0.1)
            drag(panel, from: start, to: NSPoint(x: start.x + 2, y: start.y + 1))
            await pause(0.1)
            if stops() != before + 1 { fail("overlay", "pill places", "a click with a small move didn't stop the recording") }
        }
        // A press beside the pill (the panel still taking the mouse for a moment after the pointer left) drags nothing.
        if let pill = overlay.pillOnScreen {
            let beside = NSPoint(x: pill.maxX + 30, y: pill.midY)
            let before = panel.frame
            drag(panel, from: beside, to: NSPoint(x: beside.x + 200, y: beside.y + 200))
            await pause(0.4)
            if panel.frame != before { fail("overlay", "pill places", "a press beside the pill dragged it: \(panel.frame)") }
        }

        // At the left and right, the pill stays at the edge's centre while the live text comes and grows.
        overlay.place = .left
        await pause(0.5)
        if let bare = overlay.pillOnScreen {
            overlay.setPreview("Guten Morgen, ich möchte heute Nachmittag einen Termin vereinbaren, und zwar am liebsten "
                               + "um drei Uhr, wenn das bei dir geht")
            await pause(0.8)
            if let withText = overlay.pillOnScreen, abs(withText.midY - bare.midY) > 1 {
                fail("overlay", "pill places", "at the left the pill moved \(withText.midY - bare.midY) pt when the text came")
            }
            overlay.setPreview("")
        }
        // #273: a message at the side keeps only its symbol in the upright pill; its text is beside it.
        overlay.showMessage("A message long enough to need its own bubble", duration: 10)
        await pause(0.6)
        // Only the symbol: a 44 pt circle, the text not squeezed into it.
        if let shape = overlay.pillOnScreen, abs(shape.width - 44) > 1 || abs(shape.height - 44) > 1 {
            fail("overlay", "pill places", "a message at the left makes the pill \(Int(shape.width)) × \(Int(shape.height)) pt")
        }
        overlay.showListening()
        await pause(0.5)
        // A place chosen in Settings while the pill shows moves it there.
        overlay.place = .right
        _ = await waitUntil(timeout: 2) {
            abs(panel.frame.minX - PillPlace.right.panelOrigin(panel: panel.frame.size, in: stage).x) < 1
        }
        if abs(panel.frame.minX - PillPlace.right.panelOrigin(panel: panel.frame.size, in: stage).x) > 1 {
            fail("overlay", "pill places", "a place chosen while the pill shows didn't move it: \(panel.frame)")
        }
        overlay.place = .bottom
        await pause(0.5)

        // After the release, clicks beside the pill go to the app below again.
        pointer(NSPoint(x: stage.minX + 5, y: stage.maxY - 5))
        await pause(0.15)
        if !panel.ignoresMouseEvents { fail("overlay", "pill places", "the panel still takes the mouse after a drag") }

        // A message held by the mouse doesn't hide under the pointer; it hides after the release.
        overlay.showMessage("Message", duration: 1)
        await pause(0.4)
        if overlay.pillOnScreen == nil { fail("overlay", "pill places", "no message to hold") }
        if let pill = overlay.pillOnScreen {
            let point = NSPoint(x: pill.midX, y: pill.midY)
            pointer(point)
            await pause(0.1)
            button(true)
            send(panel, .leftMouseDown, at: point)
            await pause(1)
            if overlay.model.phase == .hidden { fail("overlay", "pill places", "the pill hid while held") }
            button(false)
            send(panel, .leftMouseUp, at: point)
            _ = await waitUntil(timeout: 2) { overlay.model.phase == .hidden }
            if overlay.model.phase != .hidden { fail("overlay", "pill places", "the held pill didn't hide after the release") }
        }

        // A hold whose release never reaches the panel ends once the button is up: the pill hides and lets clicks through.
        overlay.showMessage("Message", duration: 1)
        await pause(0.4)
        if overlay.pillOnScreen == nil { fail("overlay", "pill places", "no message for the lost release") }
        if let pill = overlay.pillOnScreen {
            let point = NSPoint(x: pill.midX, y: pill.midY)
            pointer(point)
            await pause(0.1)
            button(true)
            send(panel, .leftMouseDown, at: point)
            await pause(1)
            if overlay.model.phase == .hidden { fail("overlay", "pill places", "the pill hid while held before the lost release") }
            button(false)
            pointer(NSPoint(x: stage.minX + 5, y: stage.maxY - 5))
            _ = await waitUntil(timeout: 2) { !panel.isVisible }
            if overlay.model.phase != .hidden || panel.isVisible || !panel.ignoresMouseEvents {
                fail("overlay", "pill places", "a hold whose release was lost kept the pill or the mouse")
            }
        }

        // At the top, below a meeting bar that would be covered (AC10).
        let bar = NSRect(x: stage.midX - 150, y: stage.maxY - 60, width: 300, height: 60)
        overlay.meetingBar = { bar }
        overlay.place = .top
        overlay.showMessage("A meeting is being recorded…", duration: 2)
        await pause(0.3)
        if panel.frame.maxY > bar.minY + 0.5 { fail("overlay", "pill places", "the pill at the top covers the meeting bar: \(panel.frame)") }
        overlay.hide()
        await pause(0.5)
    }

    /// A press, a drag in steps and a release, as macOS sends them to the panel; each at its point on the screen.
    private static func drag(_ window: NSWindow, from start: NSPoint, to end: NSPoint) {
        send(window, .leftMouseDown, at: start)
        for step in 1...6 {
            let t = CGFloat(step) / 6
            send(window, .leftMouseDragged, at: NSPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t))
        }
        send(window, .leftMouseUp, at: end)
    }

    private static func send(_ window: NSWindow, _ type: NSEvent.EventType, at point: NSPoint) {
        guard let event = NSEvent.mouseEvent(with: type, location: window.convertPoint(fromScreen: point), modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                             context: nil, eventNumber: 0, clickCount: 1,
                                             pressure: type == .leftMouseUp ? 0 : 1) else { return }
        window.sendEvent(event)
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
#endif
