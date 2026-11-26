import Foundation
import Testing
@testable import MurmeliKit

@Suite("Shortcuts", .timeLimit(.minutes(1)))
struct ShortcutTests {

    @Test("Key combos show modifiers in macOS order")
    func comboDisplay() {
        let shortcut = Shortcut.combo(keyCode: 49, modifiers: [.command, .shift, .option, .control])
        #expect(shortcut.displayString { _ in "Space" } == "⌃⌥⇧⌘Space")
    }

    @Test("Modifier-only shortcuts show the side of the key")
    func modifierDisplay() {
        #expect(Shortcut.defaultPushToTalk.displayString { _ in "?" } == "Right ⌥")
        #expect(Shortcut.modifierKey(.function).displayString { _ in "?" } == "fn")
    }

    @Test("Modifier-only shortcuts never carry modifiers")
    func modifierKeyHasNoModifiers() {
        let shortcut = Shortcut(kind: .modifierKey, keyCode: 61, modifiers: [.command])
        #expect(shortcut.modifiers.isEmpty)
    }

    @Test("Tells right option from left option in raw event flags")
    func detectsSide() {
        let rightOptionDown: UInt = Shortcut.Modifiers.option.rawValue | 0x40
        let leftOptionDown: UInt = Shortcut.Modifiers.option.rawValue | 0x20
        #expect(ModifierKey.rightOption.isDown(inRawFlags: rightOptionDown))
        #expect(!ModifierKey.rightOption.isDown(inRawFlags: leftOptionDown))
        #expect(ModifierKey.leftOption.isDown(inRawFlags: leftOptionDown))
    }

    @Test("Reports other modifiers held together with the key")
    func otherModifiers() {
        let flags: UInt = Shortcut.Modifiers.option.rawValue | 0x40 | Shortcut.Modifiers.command.rawValue | 0x10
        #expect(ModifierKey.rightOption.otherModifiers(inRawFlags: flags) == .command)
        let alone: UInt = Shortcut.Modifiers.option.rawValue | 0x40 | (1 << 16) // caps lock is ignored
        #expect(ModifierKey.rightOption.otherModifiers(inRawFlags: alone).isEmpty)
    }

    @Test("Round-trips through JSON")
    func codable() throws {
        let data = try JSONEncoder().encode(Shortcut.defaultToggle)
        #expect(try JSONDecoder().decode(Shortcut.self, from: data) == .defaultToggle)
    }
}
