import AVFoundation
import SwiftUI

/// The Microphone row: "Allow…" shows the system prompt the first time, later it opens System Settings.
/// Shared by Settings → General and the setup assistant, so the two never drift apart (#125, D-51).
struct MicrophonePermissionRow: View {
    @ObservedObject var permissions: Permissions
    /// "Allow…" as the page's main button (#213, AC3): in Settings → General for the first permission missing, never in
    /// the setup assistant, whose main button is Continue.
    var isMain = false

    var body: some View {
        PermissionRow(
            "Microphone", detail: "To hear you while you dictate. Audio never leaves your Mac.",
            granted: permissions.microphone == .authorized, isMain: isMain,
            action: {
                if permissions.microphone == .notDetermined {
                    Task { await permissions.requestMicrophone() }
                } else {
                    permissions.openMicrophoneSettings()
                }
            })
    }
}

/// The Accessibility row: "Allow…" shows the system prompt and opens System Settings at the same time.
struct AccessibilityPermissionRow: View {
    @ObservedObject var permissions: Permissions
    var isMain = false

    var body: some View {
        PermissionRow(
            "Accessibility", detail: permissions.accessibility
                ? "To paste the text and to use single keys as shortcuts."
                : "To paste the text and to use single keys as shortcuts. Works a few seconds after you allow it.",
            granted: permissions.accessibility, isMain: isMain,
            action: {
                permissions.requestAccessibility()
                permissions.openAccessibilitySettings()
            })
    }
}

/// "Allow…" until granted, then "Allowed".
struct PermissionRow: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let granted: Bool
    let isMain: Bool
    let action: () -> Void

    init(_ title: LocalizedStringKey, detail: LocalizedStringKey, granted: Bool, isMain: Bool = false,
         action: @escaping () -> Void) {
        self.title = title
        self.detail = detail
        self.granted = granted
        self.isMain = isMain
        self.action = action
    }

    var body: some View {
        LabeledContent {
            if granted {
                DoneLabel("Allowed")
                    .uiProbe("permissions.allowed", item: "\(title)")
            } else {
                Button("Allow…", action: action).buttonStyle(.look(isMain ? .main : .normal))
                    .uiProbe("permissions.allow", item: "\(title)")
            }
        } label: {
            DetailLabel(title: title, detail: detail)
        }
    }
}
