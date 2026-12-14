import AppKit
import MurmeliKit
import SwiftUI

/// The shared controls in `demo check` (#213, D-108): each works by click, the ring shows only for the keyboard, and what
/// VoiceOver reads of a pop-up menu. Opening a pop-up menu is tried by hand: an open menu holds the check and shows on a
/// display (D-98); so is Tab through the controls where the Mac has "Keyboard navigation" off.
extension DemoCheck {
    @MainActor
    private final class Values: ObservableObject {
        @Published var text = "Murmeli"
        @Published var on = false
        @Published var style = "Formal"
        @Published var kind = DictionaryKind.words
        @Published var pressed = 0
    }

    private struct Controls: View {
        @ObservedObject var values: Values

        var body: some View {
            VStack(alignment: .leading, spacing: DesignScale.xl) {
                TextField(text: $values.text) { Text(verbatim: "Address") }.lookField().uiProbeFrame("control", item: "field")
                Button { values.pressed += 1 } label: { Text(verbatim: "Add") }.uiProbeFrame("control", item: "button")
                LookPopUp("Style", selection: $values.style, choices: ["Formal", "Informal", "Short"].map { .init($0, $0) })
                    .uiProbeFrame("control", item: "popup")
                LookSwitch(isOn: $values.on) { Text(verbatim: "Sounds") }.uiProbeFrame("control", item: "switch")
                LookSegments("Show", selection: $values.kind, choices: DictionaryKind.allCases.map { (title: $0.title, value: $0) })
                    .uiProbeFrame("control", item: "segments")
            }
            .padding(DesignScale.xl)
            .frame(width: 420, height: 320, alignment: .topLeading)
            .murmeliLook()
        }
    }

    static func checkControls() async {
        let values = Values()
        let controller = HostingWindowController(title: "Controls", size: NSSize(width: 420, height: 320),
                                                 minimumSize: NSSize(width: 420, height: 320)) { Controls(values: values) }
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
            var shown = ["field", "button.normal", "popup", "switch"].filter { UIProbe.values["ring.\($0)"] == "shown" }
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

        // Tab through every control, each with the one ring, worked with Space and the arrows. SwiftUI gives buttons the
        // keyboard only with "Keyboard navigation" on in System Settings, and reads it past the process's own defaults.
        if NSApp.isFullKeyboardAccessEnabled {
            await checkTab(window: window, values: values, key: key, rings: rings)
        } else {
            print("SKIP controls keyboard: \"Keyboard navigation\" is off in System Settings, so Tab reaches text fields only")
        }

        // The pop-up menu is macOS's: its choices with the current one checked, its role, name and value for VoiceOver,
        // and a choice reaches the setting.
        if popup.itemTitles != ["Formal", "Informal", "Short"] || popup.titleOfSelectedItem != "Formal" {
            fail("controls", "pop-up menu", "choices \(popup.itemTitles), chosen \(popup.titleOfSelectedItem ?? "none")")
        }
        if popup.cell?.accessibilityRole() != .popUpButton || popup.accessibilityLabel() != "Style"
            || popup.cell?.accessibilityValue() as? String != "Formal" {
            fail("controls", "pop-up menu", "VoiceOver reads \(popup.cell?.accessibilityRole()?.rawValue ?? "no role"), "
                 + "\(popup.accessibilityLabel() ?? "no name"), \(popup.cell?.accessibilityValue() ?? "no value")")
        }
        popup.selectItem(at: 2)
        popup.sendAction(popup.action, to: popup.target)
        await pause(0.2)
        if values.style != "Short" { fail("controls", "pop-up menu", "the choice left the setting on \(values.style)") }
        controller.window?.close()
    }

    private static func checkTab(window: NSWindow, values: Values,
                                 key: (String, UInt16, NSEvent.ModifierFlags) async -> Void, rings: () -> [String]) async {
        var reached: [String] = []
        for _ in 0..<7 {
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
            default: break
            }
        }
        for control in ["button.normal", "popup", "switch", "segments"] where !reached.contains(control) {
            fail("controls", "keyboard", "Tab does not reach \(control), only \(reached)")
        }
    }
}
