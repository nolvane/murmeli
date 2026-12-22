#if MURMELI_TOOLS
import AppKit
import MurmeliKit
import SwiftUI

/// The shared controls in `demo check` (#213, D-108): each works by click, the ring shows only for the keyboard, and what
/// VoiceOver reads of a pop-up menu, and its menu, Murmeli's own (#249, D-128), opened by a click, the keys and VoiceOver on the
/// unseen stage. Tab through the controls is tried by hand where the Mac has "Keyboard navigation" off.
extension DemoCheck {
    @MainActor
    private final class Values: ObservableObject {
        @Published var text = "Murmeli"
        @Published var on = false
        @Published var style = "Formal"
        @Published var kind = DictionaryKind.words
        @Published var pressed = 0
        @Published var speed = 0.5
        @Published var popUpOff = false
    }

    private struct Controls: View {
        @ObservedObject var values: Values

        var body: some View {
            VStack(alignment: .leading, spacing: DesignScale.xl) {
                TextField(text: $values.text) { Text(verbatim: "Address") }.lookField().uiProbeFrame("control", item: "field")
                Button { values.pressed += 1 } label: { Text(verbatim: "Add") }.uiProbeFrame("control", item: "button")
                LookPopUp("Style", selection: $values.style, choices: ["Formal", "Informal", "Short"].map { .init($0, $0) })
                    .disabled(values.popUpOff)
                    .uiProbeFrame("control", item: "popup")
                LookSwitch(isOn: $values.on) { Text(verbatim: "Sounds") }.uiProbeFrame("control", item: "switch")
                LookSegments("Show", selection: $values.kind, choices: DictionaryKind.allCases.map { (title: $0.title, value: $0) })
                    .uiProbeFrame("control", item: "segments")
                LookSlider("Speed", value: $values.speed, in: 0.35...0.65, step: 0.05)
                    .frame(width: 260)
                    .uiProbeFrame("control", item: "slider")
            }
            .padding(DesignScale.xl)
            .frame(width: 420, height: 380, alignment: .topLeading)
            .murmeliLook()
        }
    }

    static func checkControls() async {
        let values = Values()
        let controller = HostingWindowController(title: "Controls", size: NSSize(width: 420, height: 380),
                                                 minimumSize: NSSize(width: 420, height: 380)) { Controls(values: values) }
        DemoMode.keepAlive.append(contentsOf: [values, controller] as [AnyObject])
        UIProbe.reset()
        controller.show(activating: false)
        await pause(0.6)
        guard let window = controller.window else { return fail("controls", "-", "no window") }
        @MainActor func key(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) async {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: window.windowNumber, context: nil, characters: characters,
                                                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) {
                    window.sendEvent(event)
                }
            }
            await pause(0.15)
        }
        func press(_ control: String) async {
            guard let frame = UIProbe.frames["control"]?[control] else { return fail("controls", control, "not shown") }
            click(window, at: NSPoint(x: frame.midX, y: window.frame.height - frame.midY))
            await pause(0.25)
        }
        /// The controls that show a ring now.
        func rings() -> [String] {
            var shown = ["field", "button.normal", "popup", "switch", "slider"].filter { UIProbe.values["ring.\($0)"] == "shown" }
            if UIProbe.values["focused.segments"] == "yes", LastInput.shared.isKeyboard { shown.append("segments") }
            return shown
        }

        // A click works the control and leaves no ring; only a text field shows it, since typing goes there.
        window.makeFirstResponder(nil)
        await press("switch")
        if !values.on { fail("controls", "switch", "a click did not turn it on") }
        await press("button")
        if values.pressed != 1 { fail("controls", "button", "a click pressed it \(values.pressed) times") }
        if !rings().isEmpty { fail("controls", "ring", "shown after a click: \(rings())") }
        await press("field")
        if rings() != ["field"] { fail("controls", "field", "rings \(rings()) after a click into the field") }

        // The keyboard on the pop-up menu: the ring, which the next click takes away.
        guard let popup = views(of: InvisiblePopUpButton.self, in: window.contentView).first else {
            return fail("controls", "pop-up menu", "no pop-up button")
        }
        await key("\t", 48)
        window.makeFirstResponder(popup)
        await pause(0.25)
        if rings() != ["popup"] { fail("controls", "ring", "rings \(rings()) with the keyboard on the pop-up menu") }
        await press("switch")
        if !rings().isEmpty { fail("controls", "ring", "still shown after a click: \(rings())") }
        if values.on { fail("controls", "switch", "a second click did not turn it off") }
        await press("segments")
        if values.kind != .replacements { fail("controls", "segments", "a click on the middle one chose \(values.kind.rawValue)") }
        await checkSlider(window: window, values: values, key: key, rings: rings)

        // Tab through every control, each with the one ring, worked with Space and the arrows. SwiftUI gives buttons the
        // keyboard only with "Keyboard navigation" on in System Settings, and reads it past the process's own defaults.
        if NSApp.isFullKeyboardAccessEnabled {
            await checkTab(window: window, values: values, key: key, rings: rings)
        } else {
            print("SKIP controls keyboard: \"Keyboard navigation\" is off in System Settings, so Tab reaches text fields only")
        }

        // The pop-up's choices with the current one chosen, its role, name and value for VoiceOver.
        if popup.itemTitles != ["Formal", "Informal", "Short"] || popup.titleOfSelectedItem != "Formal" {
            fail("controls", "pop-up menu", "choices \(popup.itemTitles), chosen \(popup.titleOfSelectedItem ?? "none")")
        }
        if popup.cell?.accessibilityRole() != .popUpButton || popup.accessibilityLabel() != "Style"
            || popup.cell?.accessibilityValue() as? String != "Formal" {
            fail("controls", "pop-up menu", "VoiceOver reads \(popup.cell?.accessibilityRole()?.rawValue ?? "no role"), "
                 + "\(popup.accessibilityLabel() ?? "no name"), \(popup.cell?.accessibilityValue() ?? "no value")")
        }
        await checkPopUpMenu(window: window, popup: popup, values: values)
        controller.window?.close()
    }

    /// Posts a mouse press, moves and a release at window points, as the app gets them from the event queue: the menu's own
    /// click monitor sees them and a press that opens the menu tracks the moves.
    static func postMouse(_ window: NSWindow, down: NSPoint, moves: [NSPoint] = [], up: NSPoint? = nil) async {
        clicks += 1
        func event(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: window.windowNumber, context: nil, eventNumber: clicks, clickCount: 1,
                               pressure: type == .leftMouseUp ? 0 : 1)
        }
        let events = [event(.leftMouseDown, down)] + moves.map { event(.leftMouseDragged, $0) } + [event(.leftMouseUp, up ?? moves.last ?? down)]
        for case let event? in events { NSApp.postEvent(event, atStart: false) }
        await pause(0.4)
    }

    /// The pop-up's menu (#249, D-128): Murmeli's own, under the pop-up with left edges together and at least as wide, the
    /// chosen one checked and marked, the surface pressed while it is open; a click on a choice, a press, drag and release, and
    /// the keys choose; a letter on the closed pop-up chooses without opening it; Esc and a second click close it leaving the
    /// choice; VoiceOver opens it; off, nothing opens it.
    private static func checkPopUpMenu(window: NSWindow, popup: NSPopUpButton, values: Values) async {
        @MainActor func key(_ code: UInt16, _ characters: String) async {
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil, characters: characters,
                                               charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) else { return }
            NSApp.sendEvent(event)
            await pause(0.2)
        }
        let inWindow = popup.convert(popup.bounds, to: nil)
        let surface = window.convertToScreen(inWindow)
        let center = NSPoint(x: inWindow.midX, y: inWindow.midY)
        func checked(_ menu: LookMenu) -> [String] { menu.entries.compactMap { $0.item?.isChecked == true ? $0.item?.title : nil } }
        func marked(_ menu: LookMenu) -> String? { menu.highlighted.flatMap { menu.entries[$0].item?.title } }
        func open() -> LookMenu? { LookMenu.shown.flatMap { $0.isOpen ? $0 : nil } }

        LookMenu.shown?.close()
        await postMouse(window, down: center)
        guard let menu = open() else { return fail("controls", "pop-up menu", "a click opened no menu") }
        DemoMode.keepAlive.append(menu)
        let card = menu.cardFrame
        if titles(menu) != ["Formal", "Informal", "Short"] || checked(menu) != ["Formal"] || marked(menu) != "Formal" {
            fail("controls", "pop-up menu", "opened with \(titles(menu)), checked \(checked(menu)), marked \(marked(menu) ?? "none")")
        }
        if abs(card.minX - surface.minX) > 1 || card.maxY > surface.minY + 0.5 || card.width < surface.width - 0.5 {
            fail("controls", "pop-up menu", "its menu is at \(card), the pop-up at \(surface)")
        }
        if UIProbe.values["popup.open"] != "yes" { fail("controls", "pop-up menu", "the surface isn't pressed while its menu is open") }
        if menu.window.isKeyWindow { fail("controls", "pop-up menu", "its menu took the keyboard") }
        /// A choice's middle, in the window's points.
        func spot(_ title: String) -> NSPoint {
            let line = menu.entries.firstIndex { $0.item?.title == title } ?? 0
            let screen = NSPoint(x: card.midX, y: card.maxY - MenuModel.tops(menu.entries).tops[line] - MenuModel.height(of: menu.entries[line]) / 2)
            return window.convertPoint(fromScreen: screen)
        }
        // A click on Short, in the menu's own panel, chooses it and closes the menu.
        let short = menu.window.convertPoint(fromScreen: window.convertPoint(toScreen: spot("Short")))
        await postMouse(menu.window, down: short)
        if menu.isOpen || values.style != "Short" { fail("controls", "pop-up menu", "a click on Short left \(values.style), open \(menu.isOpen)") }
        if UIProbe.values["popup.open"] == "yes" { fail("controls", "pop-up menu", "the surface stays pressed after its menu closed") }
        // A press on the pop-up, a drag to Formal and a release there choose it.
        await postMouse(window, down: center, moves: [NSPoint(x: center.x, y: center.y - 20), spot("Formal")])
        if open() != nil || values.style != "Formal" { fail("controls", "pop-up menu", "press, drag and release chose \(values.style)") }
        // A second click closes it, through the menu's own click monitor, and leaves the choice.
        await postMouse(window, down: center)
        let again = open()
        await postMouse(window, down: center)
        if again == nil || open() != nil || values.style != "Formal" {
            fail("controls", "pop-up menu", "a second click left its menu open (\(open() != nil)) or chose \(values.style)")
        }

        // The keys on the closed pop-up: Space opens it on the chosen one, Down moves, Return chooses; Up opens it; Esc
        // closes it and leaves the choice; a letter chooses the first choice with it without opening the menu.
        window.makeFirstResponder(popup)
        await key(49, " ")
        guard let spaced = open() else { return fail("controls", "pop-up menu", "Space opened no menu") }
        if marked(spaced) != "Formal" { fail("controls", "pop-up menu", "Space marked \(marked(spaced) ?? "none"), not the chosen one") }
        await key(125, String(UnicodeScalar(NSDownArrowFunctionKey)!))
        await key(36, "\r")
        if spaced.isOpen || values.style != "Informal" { fail("controls", "pop-up menu", "Down and Return chose \(values.style)") }
        await key(126, String(UnicodeScalar(NSUpArrowFunctionKey)!))
        guard let upped = open() else { return fail("controls", "pop-up menu", "Up opened no menu") }
        await key(53, "\u{1b}")
        if upped.isOpen || values.style != "Informal" { fail("controls", "pop-up menu", "Esc left it open or chose \(values.style)") }
        await key(1, "s")
        if open() != nil || values.style != "Short" { fail("controls", "pop-up menu", "typing S chose \(values.style), menu open \(open() != nil)") }
        try? await Task.sleep(for: .seconds(1.1))
        await key(3, "f")
        if open() != nil || values.style != "Formal" { fail("controls", "pop-up menu", "typing F chose \(values.style)") }

        // VoiceOver's press, on the cell and on the button, opens it too.
        for (name, press) in [("cell", { popup.cell?.accessibilityPerformPress() == true }),
                              ("button", { popup.accessibilityPerformShowMenu() })] {
            if !press() || open() == nil { fail("controls", "pop-up menu", "VoiceOver's press on the \(name) opened no menu") }
            LookMenu.shown?.close()
        }

        // Off: neither a click, nor Space, nor a letter, nor VoiceOver opens it or chooses.
        values.popUpOff = true
        await pause(0.3)
        if popup.isEnabled { fail("controls", "pop-up menu", "still on after .disabled") }
        await postMouse(window, down: center)
        await key(49, " ")
        await key(1, "s")
        _ = popup.cell?.accessibilityPerformPress()
        await pause(0.2)
        if open() != nil || values.style != "Formal" {
            LookMenu.shown?.close()
            fail("controls", "pop-up menu", "a pop-up that is off opened its menu or chose \(values.style)")
        }
        values.popUpOff = false
        await pause(0.2)
    }

    /// The design system's slider (#231, D-125): a click on its track takes the nearest step and shows no ring, a drag moves
    /// it, the arrow keys step it and stop at its ends with the ring shown, and VoiceOver's representation is macOS's slider.
    private static func checkSlider(window: NSWindow, values: Values,
                                    key: (String, UInt16, NSEvent.ModifierFlags) async -> Void, rings: () -> [String]) async {
        guard let frame = UIProbe.frames["control"]?["slider"] else { return fail("controls", "slider", "not shown") }
        // The knob's centre runs from 9 pt in to 9 pt before the end, in six steps.
        func spot(_ step: Int) -> NSPoint {
            NSPoint(x: frame.minX + LookKnob.size / 2 + (frame.width - LookKnob.size) * CGFloat(step) / 6,
                    y: window.frame.height - frame.midY)
        }
        func at(_ step: Int) -> Bool { abs(values.speed - (0.35 + 0.05 * Double(step))) < 0.001 }
        window.makeFirstResponder(nil)
        click(window, at: spot(5))
        await pause(0.25)
        if !at(5) { fail("controls", "slider", "a click on the sixth step set \(values.speed)") }
        // Between two steps, nearer the second: that one.
        var between = spot(1)
        between.x += (spot(2).x - spot(1).x) * 0.7
        click(window, at: between)
        await pause(0.25)
        if !at(2) { fail("controls", "slider", "a click nearer the third step set \(values.speed)") }
        if UIProbe.values["ring.slider"] == "shown" { fail("controls", "slider", "the ring shows after a click") }
    }

    private static func checkTab(window: NSWindow, values: Values,
                                 key: (String, UInt16, NSEvent.ModifierFlags) async -> Void, rings: () -> [String]) async {
        var reached: [String] = []
        for _ in 0..<8 {
            await key("\t", 48, [])
            // A window that isn't the key one hands no text commands to its field, so the step Tab means is taken here.
            if let editor = window.firstResponder as? NSTextView {
                editor.doCommand(by: #selector(NSResponder.insertTab(_:)))
                await pause(0.2)
            }
            let now = rings()
            if now.count > 1 { fail("controls", "ring", "more than one: \(now)") }
            guard let control = now.first else { continue }
            if reached.contains(control) { break }
            reached.append(control)
            switch control {
            case "button.normal":
                let before = values.pressed
                await key(" ", 49, [])
                if values.pressed != before + 1 { fail("controls", "button", "Space did not press it") }
            case "switch":
                let before = values.on
                await key(" ", 49, [])
                if values.on == before { fail("controls", "switch", "Space did not switch it") }
            case "segments":
                let before = values.kind
                await key("\u{F703}", 124, [.numericPad, .function])
                if values.kind == before { fail("controls", "segments", "Right left it on \(before.rawValue)") }
            case "slider":
                // One step each, and never past an end (#231, AC7).
                let before = values.speed
                await key("\u{F703}", 124, [.numericPad, .function])
                if abs(values.speed - (before + 0.05)) > 0.001 { fail("controls", "slider", "Right moved it from \(before) to \(values.speed)") }
                await key("\u{F702}", 123, [.numericPad, .function])
                if abs(values.speed - before) > 0.001 { fail("controls", "slider", "Left moved it to \(values.speed), expected \(before)") }
                for _ in 0..<8 { await key("\u{F701}", 125, [.numericPad, .function]) }
                if abs(values.speed - 0.35) > 0.001 { fail("controls", "slider", "Down stopped at \(values.speed), expected the slowest 0.35") }
                for _ in 0..<8 { await key("\u{F700}", 126, [.numericPad, .function]) }
                if abs(values.speed - 0.65) > 0.001 { fail("controls", "slider", "Up stopped at \(values.speed), expected the fastest 0.65") }
                if rings() != ["slider"] { fail("controls", "slider", "rings \(rings()) after the arrow keys, expected the slider's") }
            default: break
            }
        }
        for control in ["button.normal", "popup", "switch", "segments", "slider"] where !reached.contains(control) {
            fail("controls", "keyboard", "Tab does not reach \(control), only \(reached)")
        }
    }
}
#endif
