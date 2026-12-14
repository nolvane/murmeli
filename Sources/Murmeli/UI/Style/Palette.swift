import AppKit
import MurmeliKit
import SwiftUI

/// The accent color picked in System Settings, light and dark, when it isn't Murmeli's own (#213, D-108).
struct PersonalAccent: Equatable {
    let light: SRGB
    let dark: SRGB

    func color(dark isDark: Bool) -> SRGB { isDark ? dark : light }

    /// Murmeli's accent is named in Info.plist, so macOS gives it as the accent color until you pick one yourself.
    static func read() -> PersonalAccent? {
        func color(_ name: NSAppearance.Name) -> SRGB? {
            var found: NSColor?
            NSAppearance(named: name)?.performAsCurrentDrawingAppearance {
                found = NSColor.controlAccentColor.usingColorSpace(.sRGB)
            }
            return found.map { SRGB(red: $0.redComponent, green: $0.greenComponent, blue: $0.blueComponent) }
        }
        // The catalog's own color, which has a second value with Increase Contrast.
        let own = [false, true].map { DesignColor.ownFill(dark: false, increasedContrast: $0) }
        guard let light = color(.aqua), let dark = color(.darkAqua),
              !own.contains(where: { light.isClose(to: $0) }) else { return nil }
        return PersonalAccent(light: light, dark: dark)
    }
}

/// Follows the accent color while Murmeli runs, so its windows change with System Settings, without a restart.
@MainActor
final class AccentWatch: ObservableObject {
    static let shared = AccentWatch()
    @Published private(set) var personal: PersonalAccent?
    private var observer: NSObjectProtocol?

    private init() {
        personal = PersonalAccent.read()
        observer = NotificationCenter.default.addObserver(
            forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    private func refresh() {
        let now = PersonalAccent.read()
        if now != personal { personal = now }
    }

    /// Increase Contrast for pictures: macOS has no appearance an app can set for it.
    @Published private(set) var pretendsContrast = false

    /// An accent color or Increase Contrast for pictures and checks, without touching System Settings.
    func pretend(_ accent: PersonalAccent?) { personal = accent }
    func pretendContrast(_ on: Bool) { pretendsContrast = on }
}

private struct PersonalAccentKey: EnvironmentKey {
    static let defaultValue: PersonalAccent? = nil
}

private struct PretendContrastKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Increase Contrast, for every shared color and surface.
    var increasedContrast: Bool { colorSchemeContrast == .increased || pretendContrast }

    /// Set only for pictures, by `murmeliLook()`.
    var pretendContrast: Bool {
        get { self[PretendContrastKey.self] }
        set { self[PretendContrastKey.self] = newValue }
    }

    /// Set at each window's root by `murmeliLook()`.
    var personalAccent: PersonalAccent? {
        get { self[PersonalAccentKey.self] }
        set { self[PersonalAccentKey.self] = newValue }
    }
}

/// A color of the design system for SwiftUI (#213, D-108): light, dark, Increase Contrast and the personal accent come
/// from the view's environment.
struct LookColor: ShapeStyle, Hashable {
    let color: DesignColor

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        let dark = environment.colorScheme == .dark
        let value = color.value(dark: dark, increasedContrast: environment.increasedContrast,
                                personal: environment.personalAccent?.color(dark: dark))
        return Color.Resolved(value)
    }
}

extension Color.Resolved {
    init(_ value: DesignColor.Value) {
        self.init(red: Float(value.color.red), green: Float(value.color.green), blue: Float(value.color.blue),
                  opacity: Float(value.opacity))
    }
}

extension ShapeStyle where Self == LookColor {
    static func look(_ color: DesignColor) -> LookColor { LookColor(color: color) }
}

extension NSColor {
    /// A color of the design system for AppKit views, following the appearance it is drawn in.
    static func look(_ color: DesignColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let name = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua,
                                                   .accessibilityHighContrastDarkAqua]) ?? .aqua
            let dark = name == .darkAqua || name == .accessibilityHighContrastDarkAqua
            // Drawing happens on the main thread.
            let (personal, pretended) = MainActor.assumeIsolated { (AccentWatch.shared.personal, AccentWatch.shared.pretendsContrast) }
            let contrast = pretended || name == .accessibilityHighContrastAqua || name == .accessibilityHighContrastDarkAqua
            let value = color.value(dark: dark, increasedContrast: contrast, personal: personal?.color(dark: dark))
            return NSColor(srgbRed: value.color.red, green: value.color.green, blue: value.color.blue, alpha: value.opacity)
        }
    }
}

extension Color {
    /// Where only a `Color` fits (a gradient, a canvas). Else take the style `.look(_:)`.
    static func look(_ color: DesignColor) -> Color { Color(nsColor: .look(color)) }
}
