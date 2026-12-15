import AppKit
import MurmeliKit

/// The shortcut fields of Settings → Dictation in `demo check` (#215, D-113). Recording a shortcut takes real keys and is tried
/// by hand.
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
        let window = DemoMode.shortcutsWindow(settings: settings)
        defer {
            window.close()
            ShortcutHooks.useStandard = [:]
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
    }
}
