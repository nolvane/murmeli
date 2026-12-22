#if MURMELI_TOOLS
import AppKit
import MurmeliKit

/// The shortcut fields of Settings → Dictation in `demo check` (#215, D-113). Recording a shortcut takes real keys and is tried
/// by hand; which field records, and whether the shortcuts pause meanwhile, is checked here (#224).
extension DemoCheck {
    /// Nothing stands beside the fields, so all end at the same edge; and a menu's "Use the standard shortcut" never takes one that
    /// another row has.
    static func checkShortcutFields(_ fields: [String: CGRect], rows: Int) async {
        if fields.count != rows { fail("settings", "shortcuts", "\(fields.count) fields, expected \(rows)") }
        let edges = Set(fields.values.map { ($0.maxX * 2).rounded() / 2 })
        if edges.count > 1 { fail("settings", "shortcuts", "the fields end at \(edges.sorted())") }
        for (name, frame) in fields where abs(frame.height - DesignScale.controlHeight) > 0.5 {
            fail("settings", "shortcuts", "\(name) is \(frame.height) pt high")
        }
        let settings = AppSettings(defaults: ThrowawayDefaults.make(prefix: "murmeli.check.shortcuts"))
        for role in HotkeyManager.Role.allCases { settings[keyPath: role.setting] = nil }
        // Hands-free has Push to talk's standard shortcut: the standard one is refused there, and free again once it isn't.
        settings.toggle = .defaultPushToTalk
        let hotkeys = HotkeyManager()
        let window = DemoMode.shortcutsWindow(settings: settings, hotkeys: hotkeys)
        defer {
            window.close()
            ShortcutHooks.useStandard = [:]
            ShortcutHooks.change = [:]
            ShortcutHooks.stop = [:]
        }
        await pause(0.6)
        UIProbe.clearSeen()
        let name = HotkeyManager.Role.pushToTalk.title
        guard let useStandard = ShortcutHooks.useStandard[name] else {
            return fail("settings", "shortcuts", "no \"Use the standard shortcut\" step on \(name)")
        }
        useStandard()
        await pause(0.3)
        if settings.pushToTalk != nil { fail("settings", "shortcuts", "two rows have the same shortcut") }
        if UIProbe.seen["shortcut.refused"] != [name] { fail("settings", "shortcuts", "nothing says why the shortcut was refused") }
        // Once Hands-free lets it go, the refusal gives way to what the shortcut does, so it can't hide a line that is true now.
        UIProbe.clearSeen()
        settings.toggle = nil
        await pause(0.3)
        if UIProbe.seen["shortcut.detail"]?.contains(name) != true { fail("settings", "shortcuts", "the refusal stayed after the shortcuts changed") }
        ShortcutHooks.useStandard[name]?()
        await pause(0.3)
        if settings.pushToTalk != .defaultPushToTalk { fail("settings", "shortcuts", "the standard shortcut was not set") }

        // #228: a field's right-click opens Murmeli's menu: Change, Use the standard shortcut, and Remove behind a divider.
        let menu = await rowMenu(at: 0, in: window)
        let offered = titles(menu).map { $0.replacingOccurrences(of: " (off)", with: "") }
        if offered != [String(localized: "Change"), String(localized: "Use the standard shortcut"), String(localized: "Remove")] {
            fail("settings", "shortcuts", "a field's right-click offers \(offered)")
        }
        checkDestructive(menu, "settings")

        // #224: one field records at a time, and the shortcuts stay paused until none does.
        let hands = HotkeyManager.Role.toggle.title
        guard let changePush = ShortcutHooks.change[name], let changeHands = ShortcutHooks.change[hands],
              let stopPush = ShortcutHooks.stop[name], let stopHands = ShortcutHooks.stop[hands] else {
            return fail("settings", "shortcuts", "no Change or Esc step on \(name) or \(hands)")
        }
        changePush()
        await pause(0.3)
        changeHands()
        await pause(0.3)
        if hotkeys.recording != .toggle { fail("settings", "shortcuts", "two fields record at once (\(String(describing: hotkeys.recording)))") }
        if UIProbe.values["shortcut.listening.\(name)"] != "no" {
            fail("settings", "shortcuts", "\(name) still listens for keys after \(hands) started recording")
        }
        stopPush()
        await pause(0.3)
        if !hotkeys.isPaused { fail("settings", "shortcuts", "the shortcuts came back while \(hands) still records") }
        stopHands()
        await pause(0.3)
        if hotkeys.isPaused { fail("settings", "shortcuts", "the shortcuts stayed paused after the last field stopped") }
        // #286: going to another app while a field records ends it: its keys are let go and the shortcuts work again.
        changeHands()
        await pause(0.3)
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: NSApp)
        await pause(0.3)
        if hotkeys.isPaused || UIProbe.values["shortcut.listening.\(hands)"] != "no" {
            fail("settings", "shortcuts", "leaving Murmeli while a field records left the shortcuts paused")
        }
        // Closing a window does too, and nothing else about the row changed.
        changeHands()
        await pause(0.3)
        let other = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        other.isReleasedWhenClosed = false
        NotificationCenter.default.post(name: NSWindow.willCloseNotification, object: other)
        await pause(0.3)
        if hotkeys.isPaused { fail("settings", "shortcuts", "closing the window while a field records left the shortcuts paused") }
        if settings.toggle != nil { fail("settings", "shortcuts", "leaving changed the shortcut") }
        // Leaving the page while a field records lets the shortcuts work again.
        changeHands()
        await pause(0.3)
        if !hotkeys.isPaused { fail("settings", "shortcuts", "recording didn't pause the shortcuts") }
        window.contentView = nil
        await pause(0.3)
        if hotkeys.isPaused { fail("settings", "shortcuts", "leaving the page while a field records left the shortcuts paused") }
    }
}
#endif
