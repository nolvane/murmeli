import AppKit
import Carbon
import MurmeliKit
import SwiftUI

/// Why a shortcut was not taken, or what to press while it is being recorded; shown under the row's name (#215, D-113).
enum ShortcutHint: Equatable {
    case recording
    case needsModifier
    /// The name of the Murmeli shortcut that has it already.
    case duplicate(String)
    /// Every app or macOS uses it (#290, D-152); its keys, "⌘V".
    case neededElsewhere(String)

    var text: LocalizedStringKey {
        switch self {
        case .recording: return "Esc to cancel, ⌫ to turn off"
        case .needsModifier: return "Add ⌥ or ⌃, or tap a single modifier key"
        case .duplicate(let name): return "\(name) already uses it, pick a different one."
        case .neededElsewhere(let keys): return "\(keys) is needed in other apps, pick a different one."
        }
    }

    var isError: Bool {
        switch self {
        case .duplicate, .neededElsewhere: return true
        case .recording, .needsModifier: return false
        }
    }
}

/// A shortcut as one field (the design system's Shortcut field): click it, then press a key combo (⌥⇧Space) or tap a single
/// modifier key (right ⌥, fn). Esc cancels, ⌫ turns the shortcut off. A right-click, and VoiceOver's actions, offer Change,
/// the standard shortcut and Remove; nothing stands beside the field, so all fields end at the same edge (#215, D-113).
struct ShortcutRecorder: View {
    /// What the shortcut does, for VoiceOver.
    let title: String
    @Binding var shortcut: Shortcut?
    @Binding var hint: ShortcutHint?
    let defaultShortcut: Shortcut
    /// The app's other shortcuts by name, which this one may not take (#76), read when a shortcut is offered: the menu's
    /// step may run after another row changed.
    let otherShortcuts: () -> [(name: String, shortcut: Shortcut?)]
    /// Whether this field records: shared by every field, so starting one ends the other's recording (#224).
    @Binding var isRecording: Bool

    @State private var monitor: Any?
    @State private var pendingModifier: ModifierKey?

    var body: some View {
        Button(action: { isRecording ? stop() : start() }) {
            Group {
                if isRecording {
                    Text("Press the new shortcut").foregroundStyle(.look(.textSecondary))
                } else if let shortcut {
                    KeyCaps(caps: KeyNames.caps(shortcut)).accessibilityHidden(true)
                } else {
                    Text("Add shortcut").foregroundStyle(.look(.textSecondary))
                }
            }
            // As wide as "Add shortcut" in the longest of the app's languages, so set and empty fields are one width.
            .frame(minWidth: 140)
        }
        // The ring while it waits for the new shortcut, also after the click that started it.
        .focusRing(isRecording, always: true)
        .fixedSize()
        // A field that waits for a new shortcut stops waiting when its menu opens, so only one key monitor runs.
        .rowMenu(clicked: { if $0 == .menu, isRecording { stop() } }) { actions }
        .accessibilityLabel(Text(verbatim: title))
        // While it waits, VoiceOver says so, as the field shows it.
        .accessibilityValue(isRecording ? Text("Press the new shortcut")
                            : shortcut.map { Text(verbatim: KeyNames.display($0)) } ?? Text("Add shortcut"))
        .accessibilityAction(named: Text("Change")) { start() }
        .accessibilityAction(named: Text("Use the standard shortcut")) { accept(defaultShortcut) }
        .accessibilityAction(named: Text("Remove")) { remove() }
        .uiProbeFrame("shortcut.field", item: title)
        .uiProbeValue("shortcut.listening.\(title)", value: monitor == nil ? "no" : "yes")
        .onAppear {
            // The menu's own steps for the UI checks, which can't open a menu unseen (D-98).
            if UIProbe.isRecording {
                ShortcutHooks.useStandard[title] = { accept(defaultShortcut) }
                ShortcutHooks.change[title] = { start() }
                ShortcutHooks.stop[title] = { stop() }
                ShortcutHooks.press[title] = { handle($0) }
            }
        }
        .onDisappear { stop() }
        // Another field started recording: this one lets go of the keys and its hint (#224).
        .onChange(of: isRecording) { _, recording in
            if !recording, monitor != nil { endRecording() }
        }
    }

    /// The right-click menu, Murmeli's own (#228, D-128): Change, Use the standard shortcut, and Remove behind a divider.
    private var actions: [[RowAction]] {
        [[RowAction(title: String(localized: "Change"), run: start),
          RowAction(title: String(localized: "Use the standard shortcut"), isOff: shortcut == defaultShortcut) { accept(defaultShortcut) }],
         [RowAction(title: String(localized: "Remove"), isOff: shortcut == nil, isDestructive: true, run: remove)]]
    }

    private func start() {
        guard !isRecording else { return }
        hint = .recording
        pendingModifier = nil
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            handle(event) ? nil : event
        }
    }

    /// Ends this field's recording; another field's recording stays (#224).
    private func stop() {
        endRecording()
        if isRecording { isRecording = false }
    }

    /// Lets go of the keys and clears what the field said while it recorded.
    private func endRecording() {
        let wasRecording = monitor != nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if wasRecording { hint = nil }
    }

    private func remove() {
        shortcut = nil
        stop()
        hint = nil
    }

    /// Returns true when the event was consumed.
    private func handle(_ event: NSEvent) -> Bool {
        let raw = UInt(event.modifierFlags.rawValue)
        let modifiers = Shortcut.Modifiers(rawValue: raw).intersection([.command, .option, .control, .shift])

        switch event.type {
        case .keyDown:
            pendingModifier = nil
            let code = Int(event.keyCode)
            if modifiers.isEmpty, code == kVK_Escape {
                stop()
                return true
            }
            if modifiers.isEmpty, code == kVK_Delete || code == kVK_ForwardDelete {
                remove()
                return true
            }
            if modifiers.isEmpty, !KeyNames.functionKeys.contains(event.keyCode) {
                hint = .needsModifier
                refused()
                return true
            }
            accept(.combo(keyCode: event.keyCode, modifiers: modifiers))
            return true

        case .flagsChanged:
            guard let key = ModifierKey(rawValue: event.keyCode) else { return true }
            if key.isDown(inRawFlags: raw) {
                pendingModifier = key.otherModifiers(inRawFlags: raw).isEmpty ? key : nil
            } else if pendingModifier == key {
                accept(.modifierKey(key))
            }
            return true

        default:
            return false
        }
    }

    /// Not in `demo check`, which runs unseen and unheard.
    private func refused() { if !UIProbe.isRecording { NSSound.beep() } }

    /// Takes a shortcut unless other apps need it (#290) or another of Murmeli's has it, also the standard one.
    private func accept(_ candidate: Shortcut) {
        if candidate.isNeededElsewhere(character: KeyNames.character(for: candidate.keyCode),
                                       isFunctionKey: KeyNames.functionKeys.contains(candidate.keyCode)) {
            hint = .neededElsewhere(KeyNames.display(candidate))
            refused()
            return
        }
        if let taken = otherShortcuts().first(where: { $0.shortcut == candidate }) {
            hint = .duplicate(taken.name)
            refused()
            return
        }
        shortcut = candidate
        stop()
        hint = nil
    }
}

/// The fields' menu steps for the UI checks, set only while a check records.
@MainActor
enum ShortcutHooks {
    static var useStandard: [String: () -> Void] = [:]
    /// The menu's Change, and Esc while the field records (#224).
    static var change: [String: () -> Void] = [:]
    static var stop: [String: () -> Void] = [:]
    /// A key while the field records; answers whether the field took it, so nothing else did (#290).
    static var press: [String: (NSEvent) -> Bool] = [:]
}

extension HotkeyManager.Role {
    /// The shortcut's name, as its row shows it.
    var title: String {
        switch self {
        case .pushToTalk: return String(localized: "Push to talk")
        case .toggle: return String(localized: "Hands-free")
        case .pasteLast: return String(localized: "Paste last dictation")
        case .note: return String(localized: "Voice note")
        case .translate: return String(localized: "Translate")
        case .readAloud: return String(localized: "Read aloud")
        }
    }

    var detail: LocalizedStringKey {
        switch self {
        case .pushToTalk: return "Hold, speak, let go. Esc cancels."
        case .toggle: return "Press to start, press again to stop."
        case .pasteLast: return "Pastes it again where the cursor is."
        case .note: return "Press to start, press again to save it as a note."
        case .translate: return "Press to start, press again to paste it translated."
        case .readAloud: return "Reads the selected text. Press again or Esc to stop."
        }
    }

    /// Where the shortcut is stored; AppSettings lives on the main actor.
    @MainActor var setting: ReferenceWritableKeyPath<AppSettings, Shortcut?> {
        switch self {
        case .pushToTalk: return \.pushToTalk
        case .toggle: return \.toggle
        case .pasteLast: return \.pasteLast
        case .note: return \.note
        case .translate: return \.translate
        case .readAloud: return \.readAloud
        }
    }

    var standard: Shortcut {
        switch self {
        case .pushToTalk: return .defaultPushToTalk
        case .toggle: return .defaultToggle
        case .pasteLast: return .defaultPasteLast
        case .note: return .defaultNote
        case .translate: return .defaultTranslate
        case .readAloud: return .defaultReadAloud
        }
    }

    var item: SettingsItem {
        switch self {
        case .pushToTalk: return .pushToTalk
        case .toggle: return .handsFree
        case .pasteLast: return .pasteLast
        case .note: return .voiceNoteShortcut
        case .translate: return .translateShortcut
        case .readAloud: return .readAloud
        }
    }

    /// Translation needs the Apple Translation framework of macOS 26 (#65, D-52).
    var isAvailable: Bool { self == .translate ? AppleTranslator.isAvailable : true }
}

/// A shortcut's row: its name, what it does or what is wrong with it, and its field (#215, D-113).
struct ShortcutRow: View {
    let role: HotkeyManager.Role
    @ObservedObject var settings: AppSettings
    @ObservedObject var hotkeys: HotkeyManager
    @ObservedObject var permissions: Permissions
    @State private var hint: ShortcutHint?

    var body: some View {
        LabeledContent {
            ShortcutRecorder(
                title: role.title, shortcut: Binding(get: { settings[keyPath: role.setting] }, set: { settings[keyPath: role.setting] = $0 }),
                hint: $hint, defaultShortcut: role.standard,
                otherShortcuts: { HotkeyManager.Role.allCases.filter { $0 != role && $0.isAvailable }.map { ($0.title, settings[keyPath: $0.setting]) } },
                // One field records at a time, and the shortcuts pause until none does (#224).
                isRecording: Binding(get: { hotkeys.recording == role }, set: { on in
                    if on { hotkeys.recording = role } else if hotkeys.recording == role { hotkeys.recording = nil }
                }))
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: role.title)
                line
            }
            .uiProbe("shortcut.row", item: String(describing: role))
        }
        // "… already uses it" holds only until a shortcut changes: then the row says what is true now.
        .onChange(of: HotkeyManager.Role.allCases.map { settings[keyPath: $0.setting] }) { _, _ in
            if hint?.isError == true { hint = nil }
        }
    }

    /// What matters most now: what to press or why it was refused, then what keeps it from working, else what it does.
    @ViewBuilder private var line: some View {
        if let hint {
            HelpLine(hint.text, isError: hint.isError)
                .uiProbe(hint.isError ? "shortcut.refused" : "shortcut.hint", item: role.title)
                .uiProbeValue("shortcut.line.\(role)", value: hint.isError ? "refused" : "asks")
        } else if hotkeys.unavailable.contains(role) {
            HelpLine("Used by another app, pick a different one.", isError: true)
        } else if settings[keyPath: role.setting]?.modifierKey != nil, !permissions.accessibility {
            HStack(alignment: .firstTextBaseline, spacing: DesignScale.s) {
                HelpLine("A single key needs Accessibility access.", isError: true).fixedSize(horizontal: false, vertical: true)
                Button("Allow…") {
                    permissions.requestAccessibility()
                    permissions.openAccessibilitySettings()
                }
                .buttonStyle(.look(.link))
            }
            .uiProbe("shortcut.needsAccess", item: role.title)
        } else {
            HelpLine(role.detail).uiProbe("shortcut.detail", item: role.title)
        }
    }
}
