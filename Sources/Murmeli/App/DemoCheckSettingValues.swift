#if MURMELI_TOOLS
import AppKit
import MurmeliKit
import SwiftUI

/// Settings that must show and keep what is true (#286, D-145), with throwaway settings and stand-ins for macOS.
extension DemoCheck {
    static func checkSettingValues() async {
        checkTypingSpeed()
        checkTranslateKey()
        await checkOpenAtLogin()
        await checkMissingMicrophone()
        checkFullScreenFit()
    }

    private static func checkTypingSpeed() {
        let defaults = ThrowawayDefaults.make(prefix: "murmeli.check.typing")
        for (typed, stored) in [(300, 250), (5, 10), (72, 72)] {
            AppSettings(defaults: defaults).typingWordsPerMinute = typed
            let kept = AppSettings(defaults: defaults).typingWordsPerMinute
            if kept != stored { fail("settings", "typing speed", "\(typed) came back as \(kept) after a restart, expected \(stored)") }
        }
    }

    /// Push to talk on the same kind of key turns the translate key off for good; anything else leaves it (#307, D-160).
    private static func checkTranslateKey() {
        for (name, talk, kept) in [("the same kind of key", .modifierKey(.leftCommand), nil),
                                   ("another kind of key", .modifierKey(.rightControl), .rightCommand),
                                   ("a combination", .defaultToggle, .rightCommand)] as [(String, Shortcut, ModifierKey?)] {
            let defaults = ThrowawayDefaults.make(prefix: "murmeli.check.translatekey")
            let settings = AppSettings(defaults: defaults)
            settings.pushToTalk = .modifierKey(.rightOption)
            settings.translateKey = .rightCommand
            if AppSettings(defaults: defaults).translateKey != .rightCommand { fail("settings", "translate key", "not kept after a restart") }
            settings.pushToTalk = talk
            let restarted = AppSettings(defaults: defaults).translateKey
            if settings.translateKey != kept || restarted != kept {
                fail("settings", "translate key", "push to talk on \(name): \(String(describing: settings.translateKey)), after a restart \(String(describing: restarted))")
            }
        }
    }

    /// A throwaway window on the stage with one view.
    private static func window<Content: View>(_ view: Content, width: CGFloat = 480) -> NSWindow {
        let hosting = NSHostingView(rootView: view.padding().frame(width: width).murmeliLook())
        let window = StagedWindow(contentRect: NSRect(origin: .zero, size: hosting.fittingSize), styleMask: [.borderless],
                                  backing: .buffered, defer: false)
        window.contentView = hosting
        window.isReleasedWhenClosed = false
        DemoMode.keepAlive.append(window)
        window.orderFrontRegardless()
        return window
    }

    private static func checkOpenAtLogin() async {
        struct Refused: Error {}
        var tries: [Bool] = [], inMacOS = false, refuses = true
        LaunchAtLogin.standIn = (isEnabled: { inMacOS }, set: { on in
            tries.append(on)
            if refuses { throw Refused() }
            inMacOS = on
        })
        defer { LaunchAtLogin.standIn = nil }
        UIProbe.reset()
        let window = window(VStack { OpenAtLoginRows() }.toggleStyle(LookSwitchStyle()))
        defer { window.close() }
        await pause(0.4)
        func press() async {
            guard let frame = UIProbe.frames["general.openAtLogin"]?[""] else { return fail("settings", "open at login", "not shown") }
            click(window, at: NSPoint(x: frame.maxX - 19, y: (window.contentView?.frame.height ?? 0) - frame.midY))
            await pause(0.4)
        }
        await press()
        if tries != [true] || UIProbe.values["general.openAtLogin"] != "off, error" {
            fail("settings", "open at login", "a refused try made the changes \(tries) and shows \(UIProbe.values["general.openAtLogin"] ?? "nothing")")
        }
        refuses = false
        await press()
        if tries != [true, true] || UIProbe.values["general.openAtLogin"] != "on, no error" {
            fail("settings", "open at login", "a successful try made the changes \(tries) and shows \(UIProbe.values["general.openAtLogin"] ?? "nothing")")
        }
    }

    private static func checkMissingMicrophone() async {
        let settings = AppSettings(defaults: ThrowawayDefaults.make(prefix: "murmeli.check.microphone"))
        let builtIn = AudioInputDevice(id: 1, uid: "built-in", name: "Desk microphone")
        let headset = AudioInputDevice(id: 2, uid: "headset", name: "Headset")
        func names(_ devices: [AudioInputDevice]) async -> [String] {
            UIProbe.reset()
            let pane = DictationPane(settings: settings, hotkeys: HotkeyManager(),
                                     permissions: Permissions(preview: .authorized, accessibility: true), listMicrophones: { devices })
            let window = window(pane, width: 640)
            // Its view goes with it, else it would report again when the next one learns the name.
            defer {
                window.contentView = nil
                window.close()
            }
            await pause(0.5)
            return (UIProbe.values["dictation.microphones"] ?? "").split(separator: "|").map(String.init)
        }
        settings.microphoneUID = "headset"
        // Chosen with an older version and away since: no name is known, and the menu isn't empty.
        let unknown = await names([builtIn])
        if unknown != ["Desk microphone", String(localized: "Chosen microphone (not connected)")] { fail("settings", "microphone", "without a name: \(unknown)") }
        // Connected once: its plain name, learned for later.
        let there = await names([builtIn, headset])
        if there != ["Desk microphone", "Headset"] { fail("settings", "microphone", "connected: \(there)") }
        let away = await names([builtIn])
        if away != ["Desk microphone", String(localized: "\("Headset") (not connected)")] || settings.microphoneUID != "headset" {
            fail("settings", "microphone", "away: \(away), chosen \(settings.microphoneUID ?? "none")")
        }
        settings.microphoneUID = nil
        let standard = await names([builtIn])
        if standard != ["Desk microphone"] || settings.microphoneName != nil { fail("settings", "microphone", "system default: \(standard)") }
    }

    /// A window in full screen keeps its frame; any other one is made to fit its screen (D-50).
    private static func checkFullScreenFit() {
        final class Window: NSWindow {
            var full = false
            override var styleMask: NSWindow.StyleMask {
                get { full ? super.styleMask.union(.fullScreen) : super.styleMask }
                set { super.styleMask = newValue }
            }
        }
        guard let area = WindowStage.area else { return }
        let window = Window(contentRect: area.insetBy(dx: -40, dy: -60), styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.setFrame(area.insetBy(dx: -40, dy: -60), display: false)
        let whole = window.frame
        window.full = true
        HostingWindowController<EmptyView>.fit(window)
        if window.frame != whole { fail("window", "full screen", "\(whole) became \(window.frame)") }
        window.full = false
        HostingWindowController<EmptyView>.fit(window)
        if !area.contains(window.frame) { fail("window", "fit", "\(window.frame) is not inside \(area)") }
    }
}
#endif
