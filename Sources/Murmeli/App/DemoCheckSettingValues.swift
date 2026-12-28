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
        if #available(macOS 26, *) { await checkTranslationPacks() }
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

    /// A language pair's row with stand-ins for macOS's answer and its download question (#306, D-162), ten times as fast.
    @available(macOS 26, *)
    private static func checkTranslationPacks() async {
        struct Declined: Error {}
        var answers: [TranslationPack.Answer] = [.available], asked = 0, requests = 0, declines = false
        let packs = TranslationPacks(ask: { _ in
            asked += 1
            return answers.count > 1 ? answers.removeFirst() : answers[0]
        }, request: { _ in
            requests += 1
            // Open until it is declined or its page goes, which cancels it.
            while !declines { try await Task.sleep(for: .milliseconds(20)) }
            throw Declined()
        }, pace: 0.1)
        UIProbe.reset()
        let window = window(TranslationPackRow(pair: .init(source: "de", target: "en"), packs: packs))
        defer { window.close() }
        guard let page = window.contentView else { return fail("settings", "language pair", "no row") }
        func expect(_ value: String, _ part: String) async {
            if !(await waitUntil(timeout: 2, { UIProbe.values["translation.pack"] == value })) {
                fail("settings", "language pair", "\(part): the row says \(UIProbe.values["translation.pack"] ?? "nothing"), expected \(value)")
            }
        }
        func download() async {
            await pause(0.2)
            guard let frame = UIProbe.frames["translation.download"]?[""] else { return fail("settings", "language pair", "no Download… button") }
            click(window, at: NSPoint(x: frame.midX, y: page.frame.height - frame.midY))
        }
        func expectRequests(_ count: Int, _ part: String) {
            if requests != count { fail("settings", "language pair", "\(part): macOS was asked to download \(requests) times, expected \(count)") }
        }

        await expect("available", "missing")
        await pause(1)
        if asked != TranslationPack.answersNeeded { fail("settings", "language pair", "a missing pair was asked \(asked) times") }
        expectRequests(0, "missing")
        // Declined: the button is back, and a new click asks again.
        await download()
        await expect("downloading", "clicked")
        await pause(0.2)
        declines = true
        await expect("available", "declined")
        expectRequests(1, "declined")
        declines = false
        await download()
        await expect("downloading", "clicked again")
        await pause(0.3)
        expectRequests(2, "clicked again")
        // The page goes as the settings take it out, and comes back: the download goes on, and nothing is asked.
        page.removeFromSuperview()
        await pause(0.4)
        if !packs[.init(source: "de", target: "en")].isDownloading(at: Date()) { fail("settings", "language pair", "leaving the page ended the download") }
        window.contentView = page
        await pause(0.4)
        await expect("downloading", "back on the page")
        expectRequests(2, "back on the page")
        answers = [.installed]
        await expect("installed", "finished")
        // Two wrong answers in a row change nothing; a pair removed in System Settings does.
        answers = [.available, .available, .installed]
        packs.checkAgain()
        for _ in 0..<20 {
            await pause(0.05)
            if UIProbe.values["translation.pack"] != "installed" { fail("settings", "language pair", "a wrong answer took \"Downloaded\" away"); break }
        }
        answers = [.available]
        packs.checkAgain()
        await expect("available", "removed")
        expectRequests(2, "at the end")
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
