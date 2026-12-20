import Foundation
import MurmeliKit
import Testing

@Suite("Design colors (#213, D-108)")
struct DesignColorTests {
    static let looks = [(dark: false, contrast: false), (dark: true, contrast: false), (dark: false, contrast: true),
                        (dark: true, contrast: true)]
    /// The accent colors System Settings offers, light.
    static let macOSAccents: [String: SRGB] = [
        "blue": SRGB(0x007AFF), "purple": SRGB(0xA550A7), "pink": SRGB(0xF74F9E), "red": SRGB(0xFF5257),
        "orange": SRGB(0xF7821B), "yellow": SRGB(0xFFC600), "green": SRGB(0x62BA46), "graphite": SRGB(0x8C8C8C),
    ]
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    func color(_ color: DesignColor, _ look: (dark: Bool, contrast: Bool), on ground: SRGB = .white,
               personal: SRGB? = nil) -> SRGB {
        color.value(dark: look.dark, increasedContrast: look.contrast, personal: personal).over(ground)
    }

    @Test("Text is readable on every surface, on controls and on what is selected (AC9)")
    func text() {
        for look in Self.looks {
            for surface in [DesignColor.surfaceWindow, .surfaceContent] {
                let page = color(surface, look)
                let grounds = [page] + [DesignColor.fillControl, .fillHover, .fillRow, .accentSoft].map { color($0, look, on: page) }
                for ground in grounds {
                    for text in [DesignColor.textPrimary, .textSecondary] {
                        #expect(color(text, look, on: ground).contrast(with: ground) >= 4.5, "\(text) on \(surface) \(look)")
                    }
                }
                let pressed = color(.fillPressed, look, on: page)
                #expect(color(.textPrimary, look, on: pressed).contrast(with: pressed) >= 4.5)
            }
            let content = color(.surfaceContent, look)
            for text in [DesignColor.accent, .accentText, .danger, .stateOk] {
                #expect(color(text, look, on: content).contrast(with: content) >= 4.5, "\(text) \(look)")
            }
            let raised = color(.surfaceRaised, look)
            for text in [DesignColor.textPrimary, .textSecondary, .accent, .danger] {
                #expect(color(text, look, on: raised).contrast(with: raised) >= 4.5, "\(text) raised \(look)")
            }
            // Murmeli's own menu (#228, D-128): its text on the light accent under the pointer, with its own accent and every
            // personal one; where the text's own color reads, it is kept.
            for (name, accent) in [("own", nil)] + Self.macOSAccents.map({ ($0.key, Optional($0.value)) }) {
                let ground = DesignColor.accentSoft.value(dark: look.dark, increasedContrast: look.contrast, personal: accent).over(raised)
                for text in [DesignColor.textPrimary, .textSecondary, .danger] {
                    let shown = text.onMarkedMenuItem(dark: look.dark, increasedContrast: look.contrast, personal: accent)
                    #expect(shown.contrast(with: ground) >= 4.5, "\(text) on a marked menu item, \(name) \(look)")
                    let own = color(text, look, on: ground)
                    if own.contrast(with: ground) >= 4.5 { #expect(shown == own, "\(text) changed on a marked item, \(name) \(look)") }
                }
            }
            // The Beta tag on the Meetings row while it is chosen, light and strong, with every accent (#267, D-134): there its
            // text is primary, since secondary on the fill over the light accent stays below 4.5:1.
            let sidebar = color(.surfaceWindow, look)
            for (name, accent) in [("own", nil)] + Self.macOSAccents.map({ ($0.key, Optional($0.value)) }) {
                for chosen in [DesignColor.accentSoft, .accentSoftStrong] {
                    let row = chosen.value(dark: look.dark, increasedContrast: look.contrast, personal: accent).over(sidebar)
                    let tag = color(.fillControl, look, on: row)
                    #expect(color(.textPrimary, look, on: tag).contrast(with: tag) >= 4.5, "Beta on \(chosen), \(name) \(look)")
                }
            }
            // And on the row under the pointer, whose ground is the tag's own fill.
            let hovered = color(.fillControl, look, on: sidebar)
            let tagHovered = color(.fillControl, look, on: hovered)
            #expect(color(.textSecondary, look, on: tagHovered).contrast(with: tagHovered) >= 4.5, "Beta on a hovered row \(look)")
            let cap = color(.surfaceSegment, look)
            #expect(color(.textPrimary, look, on: cap).contrast(with: cap) >= 4.5)
            // A switch that is off, the ring and a selected row's symbol: 3:1 is enough for what isn't text.
            let off = color(.fillSwitch, look, on: content)
            #expect(off.contrast(with: content) >= 3)
        }
    }

    @Test("White text on the main button is readable at rest, under the pointer and pressed (AC9)")
    func mainButton() {
        for look in Self.looks {
            let fill = color(.accentFill, look), text = color(.onAccent, look)
            #expect(text == .white)
            for (hovered, pressed) in [(false, false), (true, false), (true, true)] {
                let ground = DesignColor.mainButtonFill(fill, text: text, hovered: hovered, pressed: pressed)
                #expect(text.contrast(with: ground) >= 4.5, "\(look) hovered \(hovered) pressed \(pressed)")
                if hovered { #expect(ground != fill) }
            }
        }
    }

    @Test("A personal accent color is followed, and the main button stays readable with each of them (AC10)")
    func personalAccent() {
        for (name, accent) in Self.macOSAccents {
            for look in Self.looks {
                #expect(color(.accent, look, personal: accent) == accent)
                let page = color(.surfaceContent, look)
                #expect(color(.accentText, look, personal: accent).contrast(with: page) >= 4.5, "link \(name) \(look)")
                let fill = color(.accentFill, look, personal: accent), text = color(.onAccent, look, personal: accent)
                for (hovered, pressed) in [(false, false), (true, false), (true, true)] {
                    let ground = DesignColor.mainButtonFill(fill, text: text, hovered: hovered, pressed: pressed)
                    #expect(text.contrast(with: ground) >= 4.5, "\(name) \(look) hovered \(hovered) pressed \(pressed)")
                }
            }
        }
        #expect(DesignColor.readableFill(for: SRGB(0xFFC600)).text != .white)
        #expect(DesignColor.readableFill(for: SRGB(0x007AFF)).text == .white)
    }

    @Test("The slider's filled track and its knob's edge stand out from the page, also with a personal accent (#231, AC10)")
    func slider() {
        for look in Self.looks {
            let page = color(.surfaceContent, look)
            #expect(color(SliderLook.knobEdge, look, on: page).contrast(with: page) >= 3, "knob edge \(look)")
            for (name, accent) in [("own", nil)] + Self.macOSAccents.map({ ($0.key, Optional($0.value)) }) {
                #expect(color(SliderLook.fill, look, on: page, personal: accent).contrast(with: page) >= 3, "fill \(name) \(look)")
            }
        }
    }

    @Test("With Increase Contrast the lines are twice as strong")
    func increasedContrast() {
        for dark in [false, true] {
            let normal = DesignColor.separator.value(dark: dark).opacity
            #expect(DesignColor.separator.value(dark: dark, increasedContrast: true).opacity == 2 * normal)
        }
    }

    /// macOS reads the app's accent color from the asset catalog and puts white text on it in menus and alerts, so it has
    /// the fill's values, never the lighter accent of dark mode (AC11).
    @Test("The asset catalog's AccentColor is the color under white text")
    func assetCatalog() throws {
        struct Catalog: Decodable {
            struct Entry: Decodable {
                struct Appearance: Decodable { let appearance: String; let value: String }
                struct Color: Decodable { let components: [String: String] }
                let appearances: [Appearance]?
                let color: Color
            }
            let colors: [Entry]
        }
        let file = Self.root.appendingPathComponent("Resources/Assets.xcassets/AccentColor.colorset/Contents.json")
        let catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: file))
        #expect(catalog.colors.count == 4)
        for entry in catalog.colors {
            let dark = entry.appearances?.contains { $0.appearance == "luminosity" && $0.value == "dark" } ?? false
            let contrast = entry.appearances?.contains { $0.appearance == "contrast" && $0.value == "high" } ?? false
            let parts = try ["red", "green", "blue"].map { name in
                let text = try #require(entry.color.components[name])
                return Double(try #require(UInt8(text.dropFirst(2), radix: 16))) / 255
            }
            let expected = DesignColor.ownFill(dark: dark, increasedContrast: contrast)
            #expect(SRGB(red: parts[0], green: parts[1], blue: parts[2]).isClose(to: expected, tolerance: 0.001),
                    "dark \(dark), contrast \(contrast)")
            #expect(expected.contrast(with: .white) >= 4.5)
        }
    }
}

@Suite("One look for every control (#213, D-108)")
struct SharedControlsTests {
    /// The windows' views take the shared styles; macOS's own control looks and text styles don't come back, nor do
    /// toolbars: every page has its own header (#214).
    @Test("No view asks for macOS's default control look or a text style of its own (AC1, AC2)")
    func sources() throws {
        let ui = DesignColorTests.root.appendingPathComponent("Sources/Murmeli/UI")
        let files = try #require(FileManager.default.enumerator(at: ui, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        #expect(files.count > 20)
        let refused = [
            // macOS's own control looks; a pop-up menu is `LookPopUp`, a switch `LookSwitch`, a field `lookField()`.
            ".bordered", ".borderless", ".borderedProminent", "toggleStyle(.checkbox)", "toggleStyle(.switch)",
            // `.plain` has no focus ring here: `.look(.plain)` does.
            ".roundedBorder", ".buttonStyle(.link)", ".buttonStyle(.plain)", "pickerStyle(.segmented)", " Picker(", "menuStyle(",
            // A slider is `LookSlider` (#231).
            " Slider(", "NSSlider(",
            // Text styles of macOS instead of the type scale.
            ".searchable(", ".toolbar {", ".font(.callout", ".font(.body", ".font(.headline", ".font(.title", ".font(.caption", ".font(.subheadline",
            "preferredFont(forTextStyle",
            // Colors of macOS instead of the design system's, whose contrast is checked above.
            "foregroundStyle(.red)", "foregroundStyle(.green)", "foregroundStyle(.orange)", "foregroundStyle(.secondary)",
            "foregroundStyle(.tertiary)", "foregroundStyle(.primary)", "foregroundStyle(.tint)", "Color.accentColor",
            "controlAccentColor", "LabelColor", ".labelColor", "controlBackgroundColor", "textBackgroundColor",
            "windowBackgroundColor", "keyboardFocusIndicatorColor",
        ]
        // Menus and the pill have their own rules, and text on the meeting cards' glass follows what is behind it.
        let ownLook = ["OverlayView.swift", "StatsMenuView.swift", "StatusItemController.swift"]
        let allowed: [String: [String]] = [
            "MeetingBar.swift": ["foregroundStyle(.secondary)"],
            // The rows the arrow keys move through, and the hidden button that gives Esc its shortcut.
            "SidebarRow.swift": [".buttonStyle(.plain)"],
            "MainWindowView.swift": [".buttonStyle(.plain)"],
            // The marmot's line drawing, drawn in a canvas.
            "MarmotViews.swift": ["LabelColor"],
        ]
        for file in files where !ownLook.contains(file.lastPathComponent) && !file.path.contains("/UI/Style/") {
            for (number, line) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").enumerated() {
                if line.trimmingCharacters(in: .whitespaces).hasPrefix("//") || line.contains("styleMask:") { continue }
                for use in refused where line.contains(use) && !(allowed[file.lastPathComponent] ?? []).contains(use) {
                    Issue.record("\(file.lastPathComponent):\(number + 1) uses \(use)")
                }
            }
        }
    }
}

@Suite("Keyboard use (#213, D-108)")
struct KeyboardUseTests {
    @Test("Tab and the arrow keys show the focus ring, typing and ⌘ shortcuts change nothing (AC4)")
    func keys() {
        for key: UInt16 in [48, 123, 124, 125, 126, 115, 119, 116, 121] {
            #expect(KeyboardUse.afterKey(key, command: false, before: false))
        }
        // A letter, Return, Space and ⌘→ leave it as it was.
        for before in [false, true] {
            #expect(KeyboardUse.afterKey(0, command: false, before: before) == before)
            #expect(KeyboardUse.afterKey(36, command: false, before: before) == before)
            #expect(KeyboardUse.afterKey(49, command: false, before: before) == before)
            #expect(KeyboardUse.afterKey(124, command: true, before: before) == before)
        }
    }
}
