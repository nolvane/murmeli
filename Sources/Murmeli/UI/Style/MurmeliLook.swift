import MurmeliKit
import SwiftUI

extension View {
    /// The shared look, at the root of every view with a window, a popover or a page of its own (#213, D-108): the type,
    /// the text colors, the buttons and the switches. Each `NSHostingController` needs it again, because nothing set on
    /// the main window reaches a settings page or a popover. Set it inside a view's body, never around it:
    /// `NotesView` finds the main window by its view's type.
    ///
    /// `onGlass` keeps the system's own text colors, which adapt to what is behind the glass (the meeting cards).
    func murmeliLook(onGlass: Bool = false) -> some View { modifier(MurmeliLook(onGlass: onGlass)) }
}

/// Every control that is off.
let disabledOpacity = 0.45

private struct MurmeliLook: ViewModifier {
    let onGlass: Bool
    @ObservedObject private var accent = AccentWatch.shared

    func body(content: Content) -> some View {
        Group {
            if onGlass {
                content
            } else {
                // One level only: a second one would also color macOS's separators. Quiet text names `.textSecondary`.
                content.foregroundStyle(.look(.textPrimary))
            }
        }
            .font(.look(.body))
            .buttonStyle(.look)
            .toggleStyle(LookSwitchStyle())
            .environment(\.personalAccent, accent.personal)
            .environment(\.pretendContrast, accent.pretendsContrast)
    }
}
