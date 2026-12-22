import Foundation

/// A global keyboard shortcut: either a key with modifiers (⌥⇧Space) or a single
/// modifier key on its own (right ⌥, fn).
public struct Shortcut: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case keyCombo
        case modifierKey
    }

    /// Modifier bits, matching `NSEvent.ModifierFlags` raw values.
    public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }

        public static let shift = Modifiers(rawValue: 1 << 17)
        public static let control = Modifiers(rawValue: 1 << 18)
        public static let option = Modifiers(rawValue: 1 << 19)
        public static let command = Modifiers(rawValue: 1 << 20)
        public static let function = Modifiers(rawValue: 1 << 23)

        public static let all: Modifiers = [.shift, .control, .option, .command, .function]

        /// macOS order: ⌃ ⌥ ⇧ ⌘
        public var symbols: String {
            var result = ""
            if contains(.function) { result += "fn " }
            if contains(.control) { result += "⌃" }
            if contains(.option) { result += "⌥" }
            if contains(.shift) { result += "⇧" }
            if contains(.command) { result += "⌘" }
            return result
        }

        /// One text per key, in the same order, for the key caps of a shortcut field (#213).
        public var caps: [String] {
            [(Modifiers.function, "fn"), (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
                .filter { contains($0.0) }.map(\.1)
        }
    }

    public var kind: Kind
    public var keyCode: UInt16
    public var modifiers: Modifiers

    public init(kind: Kind, keyCode: UInt16, modifiers: Modifiers = []) {
        self.kind = kind
        self.keyCode = keyCode
        self.modifiers = kind == .modifierKey ? [] : modifiers
    }

    public static func combo(keyCode: UInt16, modifiers: Modifiers) -> Shortcut {
        Shortcut(kind: .keyCombo, keyCode: keyCode, modifiers: modifiers)
    }

    public static func modifierKey(_ key: ModifierKey) -> Shortcut {
        Shortcut(kind: .modifierKey, keyCode: key.rawValue)
    }

    /// Hold right ⌥ to talk.
    public static let defaultPushToTalk = Shortcut.modifierKey(.rightOption)
    /// ⌥⇧Space starts and stops.
    public static let defaultToggle = Shortcut.combo(keyCode: 49, modifiers: [.option, .shift])
    /// ⌥⇧V pastes the last dictation again; set on a new installation, off on an older one until you set it (#76, D-116).
    /// 9 is the V key.
    public static let defaultPasteLast = Shortcut.combo(keyCode: 9, modifiers: [.option, .shift])
    /// ⌥⇧N starts and saves a voice note; set on a new installation (#85, D-92). 45 is the N key.
    public static let defaultNote = Shortcut.combo(keyCode: 45, modifiers: [.option, .shift])
    /// ⌥⇧T starts a dictation that is translated, a second press pastes it; set on a new installation (#65, D-52, D-116). A
    /// combination like the others, so it clashes with no ⌘ shortcut and needs no Accessibility access (#201, D-103;
    /// a tap of right ⌘ until then, which can still be recorded). 17 is the T key.
    public static let defaultTranslate = Shortcut.combo(keyCode: 17, modifiers: [.option, .shift])
    /// ⌥⇧S reads the selected text aloud; set on a new installation (#132, D-72, D-116). A combination, so it never fires
    /// while typing capitals. 1 is the S key.
    public static let defaultReadAloud = Shortcut.combo(keyCode: 1, modifiers: [.option, .shift])

    public var modifierKey: ModifierKey? {
        kind == .modifierKey ? ModifierKey(rawValue: keyCode) : nil
    }

    /// Human readable form, e.g. "⌥⇧Space" or "Right ⌥".
    /// - Parameter keyName: Resolves a key code to its label in the current keyboard layout.
    public func displayString(keyName: (UInt16) -> String) -> String {
        if let modifierKey { return modifierKey.displayName }
        return modifiers.symbols + keyName(keyCode)
    }
}

extension Shortcut {
    /// Whether other apps or macOS need this combination, so taking it for Murmeli would switch it off everywhere (#290, D-152):
    /// ⌘ alone or ⇧ alone with any key but an F key (⌘V, ⌘Q, ⇧A, ⇧←), and the few of macOS with two modifiers.
    /// - Parameters:
    ///   - character: What the key types without modifiers in the current layout, so ⇧⌘Z is found on every keyboard.
    ///   - isFunctionKey: F1 to F20, which nobody types with.
    public func isNeededElsewhere(character: String?, isFunctionKey: Bool) -> Bool {
        guard kind == .keyCombo, !isFunctionKey else { return false }
        switch modifiers {
        case [.command], [.shift]: return true
        // Redo and logging out by the letter; the screenshots by the digit's place, which types other signs on some keyboards.
        case [.shift, .command]: return ["z", "q"].contains(character?.lowercased()) || [20, 21, 23].contains(keyCode)
        // Locking the screen, and Force Quit (Esc).
        case [.control, .command]: return character?.lowercased() == "q"
        case [.option, .command]: return keyCode == 53
        default: return false
        }
    }
}

/// Modifier keys that can be used on their own, identified by their hardware key code.
public enum ModifierKey: UInt16, CaseIterable, Sendable {
    case rightCommand = 54
    case leftCommand = 55
    case leftShift = 56
    case leftOption = 58
    case leftControl = 59
    case rightShift = 60
    case rightOption = 61
    case rightControl = 62
    case function = 63

    /// Device-dependent bit in `NSEvent.ModifierFlags.rawValue` / `CGEventFlags` that tells left from right.
    public var deviceMask: UInt {
        switch self {
        case .leftControl: return 0x0000_0001
        case .leftShift: return 0x0000_0002
        case .rightShift: return 0x0000_0004
        case .leftCommand: return 0x0000_0008
        case .rightCommand: return 0x0000_0010
        case .leftOption: return 0x0000_0020
        case .rightOption: return 0x0000_0040
        case .rightControl: return 0x0000_2000
        case .function: return Shortcut.Modifiers.function.rawValue
        }
    }

    /// The device-independent flag this key sets.
    public var flag: Shortcut.Modifiers {
        switch self {
        case .leftCommand, .rightCommand: return .command
        case .leftShift, .rightShift: return .shift
        case .leftOption, .rightOption: return .option
        case .leftControl, .rightControl: return .control
        case .function: return .function
        }
    }

    public var displayName: String {
        switch self {
        case .rightCommand: return "Right ⌘"
        case .leftCommand: return "Left ⌘"
        case .leftShift: return "Left ⇧"
        case .rightShift: return "Right ⇧"
        case .leftOption: return "Left ⌥"
        case .rightOption: return "Right ⌥"
        case .leftControl: return "Left ⌃"
        case .rightControl: return "Right ⌃"
        case .function: return "fn"
        }
    }

    /// Whether this key is held down, given the raw modifier flags of an event.
    public func isDown(inRawFlags rawFlags: UInt) -> Bool {
        rawFlags & deviceMask != 0
    }

    /// Other modifiers held at the same time (ignores caps lock and this key's own flag).
    public func otherModifiers(inRawFlags rawFlags: UInt) -> Shortcut.Modifiers {
        Shortcut.Modifiers(rawValue: rawFlags).intersection(.all).subtracting(flag)
    }
}
