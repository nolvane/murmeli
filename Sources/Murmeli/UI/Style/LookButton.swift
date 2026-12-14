import MurmeliKit
import SwiftUI

/// The kinds of button in Murmeli's windows (#213, D-108, the design system's Button).
enum LookButtonKind {
    /// A light neutral ground.
    case normal
    /// The one thing the page is for, at most one per page: the accent fill with readable text. Return presses a
    /// button only with `.keyboardShortcut(.defaultAction)`, which doesn't color it by itself.
    case main
    /// A symbol alone, 30 by 30 pt, no ground until the pointer is on it.
    case symbol
    /// The info button after a label: a small symbol with a larger area to click, taking only the symbol's room.
    case info
    /// Text in the accent color, for a link.
    case link
    /// A surface that draws itself (a sidebar's row, a round button): only the keyboard's ring is added.
    case plain
}

/// Every button in Murmeli's windows: flat, 30 pt high, 8 pt corners (`docs/design.md` 4.1.1).
struct LookButtonStyle: ButtonStyle {
    var kind = LookButtonKind.normal

    func makeBody(configuration: Configuration) -> some View {
        LiveButton(kind: kind, configuration: configuration)
    }

    private struct LiveButton: View {
        let kind: LookButtonKind
        let configuration: Configuration
        @State private var hovered = false
        @Environment(\.isFocused) private var focused
        /// Tells the buttons of one page apart in `demo check`.
        @State private var id = UUID().uuidString

        var body: some View {
            LookButtonFace(kind: kind, destructive: configuration.role == .destructive, hovered: hovered,
                           pressed: configuration.isPressed, focused: focused) { configuration.label }
                .onHover { hovered = $0 }
                .uiProbe("look.\(kind)", item: id)
        }
    }
}

extension ButtonStyle where Self == LookButtonStyle {
    static var look: LookButtonStyle { LookButtonStyle() }
    static func look(_ kind: LookButtonKind) -> LookButtonStyle { LookButtonStyle(kind: kind) }
}

extension View {
    /// A menu button ("Add language", a … button) in the shared look; the menu itself is macOS's.
    func lookMenu(_ kind: LookButtonKind = .normal) -> some View {
        menuStyle(.button).buttonStyle(.look(kind)).menuIndicator(.hidden).fixedSize()
    }
}

/// A button as it looks in a state, for the style and for the pictures of all states.
struct LookButtonFace<Label: View>: View {
    let kind: LookButtonKind
    var destructive = false
    var hovered = false
    var pressed = false
    var focused = false
    @ViewBuilder let label: Label
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        surface
            .focusRing(focused && isEnabled, probe: "button.\(kind)")
            .opacity(isEnabled ? 1 : disabledOpacity)
            .contentShape(Rectangle())
            // The info button's room for the pointer is larger than its place in the line.
            .padding(kind == .info ? -(Self.infoArea - Self.infoSymbol) / 2 : 0)
    }

    static var infoArea: CGFloat { 28 }
    static var infoSymbol: CGFloat { 14 }

    @ViewBuilder private var surface: some View {
        switch kind {
        case .normal:
            label
                .font(.look(.rowLabel))
                .lineLimit(1)
                .foregroundStyle(.look(destructive ? .danger : .textPrimary))
                .padding(.horizontal, DesignScale.m)
                .frame(height: DesignScale.controlHeight)
                .modifier(ControlGround(fill: ground))
        case .main:
            label
                .font(.look(.rowLabel))
                .lineLimit(1)
                .foregroundStyle(.look(.onAccent))
                .padding(.horizontal, DesignScale.m)
                .frame(height: DesignScale.controlHeight)
                .background(MainButtonFill(hovered: hovered && isEnabled, pressed: pressed),
                            in: RoundedRectangle(cornerRadius: DesignScale.controlRadius, style: .continuous))
                .modifier(ControlGround())
        case .symbol:
            label
                .labelStyle(.iconOnly)
                .font(.look(.body))
                .imageScale(.large)
                .foregroundStyle(.look(destructive ? .danger : hovered && isEnabled ? .textPrimary : .textSecondary))
                .frame(width: DesignScale.controlHeight, height: DesignScale.controlHeight)
                .modifier(ControlGround(fill: pressed || hovered && isEnabled ? ground : nil))
        case .info:
            label
                .labelStyle(.iconOnly)
                .font(.system(size: Self.infoSymbol))
                .foregroundStyle(.look(hovered && isEnabled ? .textPrimary : .textSecondary))
                .frame(width: Self.infoArea, height: Self.infoArea)
        case .link:
            label
                .foregroundStyle(.look(.accentText))
                .underline(hovered && isEnabled)
        case .plain:
            label
        }
    }

    private var ground: DesignColor { pressed ? .fillPressed : hovered && isEnabled ? .fillHover : .fillControl }
}

/// The main button's ground in each state, readable under its text.
private struct MainButtonFill: ShapeStyle {
    let hovered: Bool
    let pressed: Bool

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        let dark = environment.colorScheme == .dark, contrast = environment.increasedContrast
        let personal = environment.personalAccent?.color(dark: dark)
        let fill = DesignColor.accentFill.value(dark: dark, increasedContrast: contrast, personal: personal).color
        let text = DesignColor.onAccent.value(dark: dark, increasedContrast: contrast, personal: personal).color
        return Color.Resolved(DesignColor.Value(DesignColor.mainButtonFill(fill, text: text, hovered: hovered, pressed: pressed)))
    }
}
