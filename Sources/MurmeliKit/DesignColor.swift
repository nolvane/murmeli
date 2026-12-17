import Foundation

/// A color without transparency, its parts from 0 to 1 in sRGB.
public struct SRGB: Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// `0x5B4FE0`
    public init(_ hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }

    public static let white = SRGB(0xFFFFFF)
    public static let black = SRGB(0x000000)

    /// WCAG 2.2's relative luminance.
    public var luminance: Double {
        func linear(_ part: Double) -> Double { part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// WCAG 2.2's contrast ratio, from 1 to 21.
    public func contrast(with other: SRGB) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// This color in front of another, `amount` from 0 (only the other) to 1 (only this one).
    public func mixed(into other: SRGB, amount: Double) -> SRGB {
        SRGB(red: red * amount + other.red * (1 - amount), green: green * amount + other.green * (1 - amount),
                 blue: blue * amount + other.blue * (1 - amount))
    }

    /// Every part times `factor`: above 1 lighter, below 1 darker.
    public func scaled(by factor: Double) -> SRGB {
        SRGB(red: min(red * factor, 1), green: min(green * factor, 1), blue: min(blue * factor, 1))
    }

    /// Whether two colors are the same to the eye (a color space conversion changes the last digits).
    public func isClose(to other: SRGB, tolerance: Double = 0.02) -> Bool {
        abs(red - other.red) <= tolerance && abs(green - other.green) <= tolerance && abs(blue - other.blue) <= tolerance
    }
}

/// The windows' colors (#213, D-108, `docs/design.md` 4.1.3), each once, for light, dark and Increase Contrast. The
/// dictation pill keeps its own (`OverlayPalette`, `docs/design.md` 3).
public enum DesignColor: String, CaseIterable, Sendable {
    /// Symbols, focus rings and bars.
    case accent
    /// A link: the accent, moved until it can be read on a page when it is a personal one.
    case accentText
    /// The main button and a switch that is on; `onAccent` is readable on it.
    case accentFill, onAccent
    /// What is selected, and what is selected while the keyboard is used.
    case accentSoft, accentSoftStrong
    case textPrimary, textSecondary
    case separator
    /// The sidebar, a page, what floats over a page, and the light part inside a control.
    case surfaceWindow, surfaceContent, surfaceRaised, surfaceSegment
    /// A control's ground at rest, under the pointer and pressed, a row under the pointer, a switch that is off.
    case fillControl, fillHover, fillPressed, fillRow, fillSwitch
    case danger, stateOk

    public struct Value: Hashable, Sendable {
        public let color: SRGB
        public let opacity: Double

        public init(_ color: SRGB, _ opacity: Double = 1) {
            self.color = color
            self.opacity = opacity
        }

        /// What the eye sees of this color in front of a ground.
        public func over(_ ground: SRGB) -> SRGB { color.mixed(into: ground, amount: opacity) }
    }

    /// Murmeli's own accent under white text: what macOS shows as the app's accent (`AccentColor` in the asset
    /// catalog has the same values), in menus and alerts too.
    public static func ownFill(dark: Bool, increasedContrast: Bool) -> SRGB {
        switch (dark, increasedContrast) {
        case (false, false): return SRGB(0x5B4FE0)
        case (true, false): return SRGB(0x6A5DF0)
        case (false, true): return SRGB(0x4A3FC8)
        case (true, true): return SRGB(0x5B4FE0)
        }
    }

    /// The color's value. `personal` is the accent color the person picked in System Settings, nil for Murmeli's.
    public func value(dark: Bool, increasedContrast: Bool = false, personal: SRGB? = nil) -> Value {
        let ink = dark ? SRGB(0xF0F0F5) : SRGB(0x1D1D2B)
        switch self {
        case .accent:
            if let personal { return Value(personal) }
            if increasedContrast { return Value(SRGB(dark ? 0xB4ADFF : 0x4A3FC8)) }
            return Value(SRGB(dark ? 0x978DFF : 0x5B4FE0))
        case .accentText:
            guard let personal else { return Self.accent.value(dark: dark, increasedContrast: increasedContrast) }
            let page = Self.surfaceContent.value(dark: dark).color
            var text = personal
            while text.contrast(with: page) < Self.minimumContrast { text = (dark ? SRGB.white : .black).mixed(into: text, amount: 0.04) }
            return Value(text)
        case .accentFill:
            if let personal { return Value(Self.readableFill(for: personal).fill) }
            return Value(Self.ownFill(dark: dark, increasedContrast: increasedContrast))
        case .onAccent:
            if let personal { return Value(Self.readableFill(for: personal).text) }
            return Value(.white)
        case .accentSoft:
            return Value(personal ?? SRGB(dark ? 0x8276FF : 0x5B4FE0), dark ? 0.24 : 0.13)
        case .accentSoftStrong:
            return Value(personal ?? SRGB(dark ? 0x8276FF : 0x5B4FE0), dark ? 0.34 : 0.20)
        case .textPrimary: return Value(ink)
        case .textSecondary: return Value(SRGB(dark ? 0xB6B6C2 : 0x5F5F6C))
        case .separator: return Value(ink, (dark ? 0.11 : 0.10) * (increasedContrast ? 2 : 1))
        case .surfaceWindow: return Value(SRGB(dark ? 0x1A1A20 : 0xF6F6F9))
        case .surfaceContent: return Value(SRGB(dark ? 0x222229 : 0xFFFFFF))
        case .surfaceRaised: return Value(SRGB(dark ? 0x2E2E37 : 0xFFFFFF))
        case .surfaceSegment: return Value(SRGB(dark ? 0x4A4A56 : 0xFFFFFF))
        case .fillControl: return Value(ink, dark ? 0.09 : 0.06)
        case .fillHover: return Value(ink, dark ? 0.14 : 0.10)
        case .fillPressed: return Value(ink, dark ? 0.20 : 0.15)
        case .fillRow: return Value(ink, dark ? 0.05 : 0.035)
        case .fillSwitch: return Value(ink, dark ? 0.40 : 0.48)
        case .danger: return Value(SRGB(dark ? 0xFF8A97 : 0xB8283F))
        case .stateOk: return Value(SRGB(dark ? 0x4CD98A : 0x1B7D44))
        }
    }

    /// A personal accent color as a ground for text: white text as macOS has it, the color as much darker as white
    /// needs for 4.5:1; near-black text on one too light for that, such as yellow.
    public static func readableFill(for accent: SRGB) -> (fill: SRGB, text: SRGB) {
        guard accent.contrast(with: .white) >= 3 else { return (accent, SRGB(0x1D1D2B)) }
        var fill = accent
        while fill.contrast(with: .white) < minimumContrast { fill = fill.scaled(by: 0.98) }
        return (fill, .white)
    }

    /// The least contrast of text against its ground (WCAG 2.2, AA).
    public static let minimumContrast = 4.5

    /// This text color on a marked item of Murmeli's menu (#228, D-128): the light accent over the raised card. The text keeps
    /// its own color where that reads at 4.5:1 and is made only as much lighter (dark) or darker (light) as it needs, as
    /// `accentText` does for a personal accent: a bright accent such as yellow makes the ground light in dark mode.
    public func onMarkedMenuItem(dark: Bool, increasedContrast: Bool, personal: SRGB?) -> SRGB {
        let raised = Self.surfaceRaised.value(dark: dark, increasedContrast: increasedContrast).color
        let ground = Self.accentSoft.value(dark: dark, increasedContrast: increasedContrast, personal: personal).over(raised)
        var text = value(dark: dark, increasedContrast: increasedContrast, personal: personal).over(ground)
        let toward = ground.luminance < 0.18 ? SRGB.white : .black
        for _ in 0..<50 where text.contrast(with: ground) < Self.minimumContrast { text = toward.mixed(into: text, amount: 0.04) }
        return text
    }

    /// The main button's ground: lighter under the pointer, darker where a lighter one would make its text hard to read
    /// (white text in dark mode, 4.2:1), and darker while pressed.
    public static func mainButtonFill(_ fill: SRGB, text: SRGB, hovered: Bool, pressed: Bool) -> SRGB {
        if pressed { return fill.scaled(by: 0.92) }
        guard hovered else { return fill }
        let lighter = fill.scaled(by: 1.08)
        return lighter.contrast(with: text) >= minimumContrast ? lighter : fill.scaled(by: 0.96)
    }
}

/// The colors of the design system's slider (#231, D-125), kept here so their contrast is tested: the track up to the knob,
/// and the line around the white knob, which sits on the page rather than on a fill.
public enum SliderLook {
    public static let fill = DesignColor.accentText
    public static let knobEdge = DesignColor.fillSwitch
}
