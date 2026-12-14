import AppKit
import Carbon
import MurmeliKit
import SwiftUI

/// Click, then press a key combo (⌥⇧Space) or tap a single modifier key (right ⌥, fn).
/// Esc cancels, ⌫ turns the shortcut off.
struct ShortcutRecorder: View {
    @Binding var shortcut: Shortcut?
    let defaultShortcut: Shortcut
    /// The other shortcut, which this one must not duplicate.
    /// The app's other shortcuts, which this one may not take (#76: three of them).
    let otherShortcuts: [Shortcut?]
    let onRecordingChange: (Bool) -> Void

    @State private var isRecording = false
    @State private var monitor: Any?
    @State private var pendingModifier: ModifierKey?
    @State private var hint: Hint?

    private enum Hint {
        case recording
        case needsModifier
        case duplicate

        var text: LocalizedStringKey {
            switch self {
            case .recording: return "Esc to cancel, ⌫ to turn off"
            case .needsModifier: return "Add ⌘, ⌥, ⌃ or ⇧, or tap a single modifier key"
            case .duplicate: return "Already used by another Murmeli shortcut"
            }
        }
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: DesignScale.xs) {
            HStack(spacing: DesignScale.s) {
                Button(action: { isRecording ? stop() : start() }) {
                    Group {
                        if isRecording {
                            Text("Press a shortcut…").foregroundStyle(.look(.textSecondary))
                        } else if let shortcut {
                            KeyCaps(caps: KeyNames.caps(shortcut))
                                .accessibilityElement()
                                .accessibilityLabel(Text(verbatim: KeyNames.display(shortcut)))
                        } else {
                            Text(verbatim: KeyNames.display(nil)).foregroundStyle(.look(.textSecondary))
                        }
                    }
                        .frame(minWidth: 110)
                }
                // The ring while it waits for the new shortcut, also after the click that started it.
                .focusRing(isRecording, always: true)

                if !isRecording, shortcut != defaultShortcut {
                    Button("Default") { shortcut = defaultShortcut }
                        .buttonStyle(.look(.link))
                        .help("Use \(KeyNames.display(defaultShortcut))")
                }
                if !isRecording, shortcut != nil {
                    Button { shortcut = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.look(.info))
                        .help("Turn this shortcut off")
                }
            }
            if let hint {
                Text(hint.text).font(.look(.help)).foregroundStyle(.look(.textSecondary))
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        hint = .recording
        pendingModifier = nil
        isRecording = true
        onRecordingChange(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            handle(event) ? nil : event
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if isRecording {
            isRecording = false
            onRecordingChange(false)
        }
        if hint == .recording { hint = nil }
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
                shortcut = nil
                stop()
                return true
            }
            if modifiers.isEmpty, !KeyNames.functionKeys.contains(event.keyCode) {
                hint = .needsModifier
                NSSound.beep()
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

    private func accept(_ candidate: Shortcut) {
        if otherShortcuts.contains(candidate) {
            hint = .duplicate
            NSSound.beep()
            return
        }
        shortcut = candidate
        hint = nil
        stop()
    }
}
