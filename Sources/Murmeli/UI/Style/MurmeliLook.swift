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

extension View {
    /// Murmeli's ring around a control that stays macOS's own (a slider, a stepper). `always` for a text editor, as for a
    /// text field.
    func systemControlRing(always: Bool = false) -> some View { modifier(SystemControlRing(always: always)) }

    /// An empty page's texts (`ContentUnavailableView`): its description in the secondary text color, not a paler one.
    func lookEmptyPage() -> some View { foregroundStyle(.look(.textPrimary), .look(.textSecondary)) }
}

private struct SystemControlRing: ViewModifier {
    let always: Bool
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content.focused($focused).focusRing(focused, always: always)
    }
}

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
            // macOS would draw its own ring around a focused button besides Murmeli's, also after a click.
            .focusEffectDisabled()
            .environment(\.personalAccent, accent.personal)
            .environment(\.pretendContrast, accent.pretendsContrast)
    }
}
