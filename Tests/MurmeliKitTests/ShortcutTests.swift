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

    // MARK: - Combinations other apps need (#290, D-152)

    private func needed(_ keyCode: UInt16, _ modifiers: Shortcut.Modifiers, types character: String?, isFunctionKey: Bool = false) -> Bool {
        Shortcut.combo(keyCode: keyCode, modifiers: modifiers).isNeededElsewhere(character: character, isFunctionKey: isFunctionKey)
    }

    @Test("⌘ or ⇧ alone is refused with every key but an F key")
    func singleModifier() {
        for (code, character) in [(9, "v"), (8, "c"), (13, "w"), (12, "q"), (49, " "), (48, "\t")] as [(UInt16, String)] {
            #expect(needed(code, .command, types: character))
        }
        #expect(needed(0, .shift, types: "a"))
        #expect(needed(123, .shift, types: nil), "⇧ and an arrow selects text")
        #expect(!needed(96, .command, types: nil, isFunctionKey: true))
        #expect(!needed(96, .shift, types: nil, isFunctionKey: true))
        #expect(!needed(96, [], types: nil, isFunctionKey: true))
    }

    @Test("Redo goes by the letter: Z has another place on a QWERTZ keyboard")
    func redo() {
        #expect(needed(6, [.shift, .command], types: "z"))
        #expect(needed(16, [.shift, .command], types: "z"))
        #expect(!needed(16, [.shift, .command], types: "y"))
    }

    @Test("macOS's own combinations with two modifiers")
    func system() {
        #expect(needed(12, [.shift, .command], types: "q"))
        #expect(needed(12, [.control, .command], types: "q"))
        #expect(needed(53, [.option, .command], types: nil))
        for digit in [20, 21, 23] as [UInt16] { #expect(needed(digit, [.shift, .command], types: nil)) }
    }

    @Test("Every standard shortcut, single keys, and other combinations stay free")
    func free() {
        for shortcut in [Shortcut.defaultPushToTalk, .defaultToggle, .defaultPasteLast, .defaultNote, .defaultTranslate, .defaultReadAloud] {
            #expect(!shortcut.isNeededElsewhere(character: "v", isFunctionKey: false))
        }
        #expect(!Shortcut.modifierKey(.rightCommand).isNeededElsewhere(character: nil, isFunctionKey: false))
        #expect(!needed(9, .option, types: "v"))
        #expect(!needed(9, .control, types: "v"))
        #expect(!needed(40, [.shift, .command], types: "k"))
        #expect(!needed(12, [.shift, .command, .option], types: "q"))
    }
}
