#if MURMELI_TOOLS
import MurmeliKit
import SwiftUI

/// Every shared control in every state on one sheet (#213, D-108), for `render-previews`: a change to a style is looked at
/// here once, in light, dark and with Increase Contrast.
struct LookSheet: View {
    @State private var on = true
    @State private var off = false
    @State private var text = "mail.example.com"
    @State private var empty = ""
    @State private var kind = DictionaryKind.words
    @State private var style = "Formal"
    @State private var speed = 0.5
    @State private var slowest = 0.35

    var body: some View {
        VStack(alignment: .leading, spacing: DesignScale.l) {
            row("Button") { states(.normal) { Text(verbatim: "Import…") } }
            row("Main button") { states(.main) { Text(verbatim: "Add word") } }
            row("Symbol button") { states(.symbol) { Image(systemName: "ellipsis") } }
            row("Info button, link") {
                HStack(spacing: DesignScale.xl) {
                    states(.info) { Image(systemName: "info.circle") }
                    states(.link) { Text(verbatim: "Learn more") }
                }
            }
            row("Destructive") { LookButtonFace(kind: .normal, destructive: true) { Text(verbatim: "Clear history") } }
            row("Pop-up menu") {
                HStack(spacing: DesignScale.l) {
                    LookPopUpFace(title: "Formal").frame(width: 130)
                    LookPopUpFace(title: "Formal", hovered: true).frame(width: 130)
                    LookPopUpFace(title: "Formal", open: true).frame(width: 130)
                    LookPopUpFace(title: "Formal").focusRing(true, always: true).frame(width: 130)
                    LookPopUpFace(title: "Formal").frame(width: 130).disabled(true)
                }
            }
            row("Pop-up menu, working") {
                HStack(spacing: DesignScale.l) {
                    LookPopUp("Style", selection: $style, choices: [.init("Formal", "Formal"), .init("Short", "Short")])
                    LookPopUp("Style", selection: $style, choices: [.init("Formal", "Formal")], width: 80)
                }
            }
            row("Pop-up menu, open") {
                // A pop-up with its menu open under it (#249, D-128): left edges together, the chosen one checked and marked.
                // The menu's view has room for its shadow around the card: taken back, so the card's edge meets the pop-up's.
                VStack(alignment: .leading, spacing: 0) {
                    LookPopUpFace(title: "Informal", open: true).frame(width: 160)
                    LookMenuView(state: Self.popUpMenuState)
                        .padding(.leading, -LookMenu.shadowRoom)
                        .padding(.top, 4 - LookMenu.shadowRoom)
                }
            }
            row("Menu") {
                // Murmeli's own menu (#228, D-128): a marked item, a key, a checkmark, one that is off, and Delete behind a divider.
                LookMenuView(state: Self.menuState)
            }
            row("Switch") {
                HStack(spacing: DesignScale.l) {
                    LookSwitchFace(isOn: true)
                    LookSwitchFace(isOn: false)
                    LookSwitchFace(isOn: true).focusRing(true, always: true, radius: LookSwitchFace.size.height / 2)
                    LookSwitch(isOn: $on) { Text(verbatim: "On") }.disabled(true)
                    LookSwitch(isOn: $off) { Text(verbatim: "Off") }.disabled(true)
                }
            }
            row("Slider") {
                HStack(spacing: DesignScale.l) {
                    LookSlider("Speed", value: $speed, in: 0.35...0.65, step: 0.05).frame(width: 160)
                    LookSlider("Speed", value: $slowest, in: 0.35...0.65, step: 0.05).frame(width: 160)
                    LookSlider("Speed", value: $speed, in: 0.35...0.65, step: 0.05, ringShown: true).frame(width: 160)
                    LookSlider("Speed", value: $speed, in: 0.35...0.65, step: 0.05).frame(width: 160).disabled(true)
                }
            }
            row("Beta tag") {
                // On the page and on the meeting cards' glass (#267, D-134).
                HStack(spacing: DesignScale.l) {
                    BetaTag()
                    BetaTag(onGlass: true)
                        .padding(DesignScale.s)
                        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                }
            }
            row("Segments") {
                HStack(spacing: DesignScale.l) {
                    LookSegments("Show", selection: $kind, choices: DictionaryKind.allCases.map { (title: $0.title, value: $0) })
                    LookSegments("Show", selection: $kind, choices: DictionaryKind.allCases.map { (title: $0.title, value: $0) })
                        .disabled(true)
                }
            }
            row("Fields") {
                HStack(spacing: DesignScale.l) {
                    TextField("Address", text: $text).lookField().frame(width: 160)
                    TextField("Address", text: $text).lookField(inRow: true).focusRing(true, always: true).frame(width: 160)
                    LookSearchField(prompt: "Search settings", text: $empty).frame(width: 180)
                    LookSearchField(prompt: "Search settings", text: $text).frame(width: 180).disabled(true)
                }
            }
            row("Shortcut field") {
                HStack(spacing: DesignScale.l) {
                    LookButtonFace(kind: .normal) { KeyCaps(caps: ["⌥", "⇧", "Space"]) }
                    LookButtonFace(kind: .normal) { KeyCaps(caps: ["Right ⌥"]) }
                }
            }
            row("Selection") {
                HStack(spacing: DesignScale.l) {
                    ForEach([DesignColor.accentSoft, .accentSoftStrong, .fillRow], id: \.self) { ground in
                        HStack { Image(systemName: "clock.arrow.circlepath").foregroundStyle(.look(.accent))
                            Text(verbatim: "History"); Text(verbatim: "14:05").foregroundStyle(.look(.textSecondary)) }
                            .padding(DesignScale.s)
                            .background(.look(ground), in: RoundedRectangle(cornerRadius: DesignScale.controlRadius))
                    }
                }
            }
            row("Type") {
                VStack(alignment: .leading, spacing: DesignScale.xs) {
                    ForEach(LookText.allCases, id: \.self) { style in Text(verbatim: "\(style) \(Int(style.size))").font(.look(style)) }
                }
            }
            row("States") {
                HStack(spacing: DesignScale.l) {
                    Label { Text(verbatim: "Allowed") } icon: { Image(systemName: "checkmark.circle.fill") }.foregroundStyle(.look(.stateOk))
                    Text(verbatim: "This website already has a rule.").foregroundStyle(.look(.danger))
                    Text(verbatim: "Help in secondary").font(.look(.help)).foregroundStyle(.look(.textSecondary))
                }
            }
        }
        .padding(DesignScale.xl)
        .background(.look(.surfaceContent))
        .murmeliLook()
    }

    private static let menuState: LookMenuState = {
        let state = LookMenuState(entries: MenuModel.entries([
            [.item(.init(title: "Edit", key: "↩")), .item(.init(title: "Copy", key: "⌘C")), .item(.init(title: "Compare", isOff: true))],
            [.title("Vocabulary packs"), .item(.init(title: "Developer", isChecked: true)), .item(.init(title: "Medicine", isChecked: false))],
            [.item(.init(title: "Delete", key: "⌫", isDestructive: true))],
        ]))
        state.highlighted = 0
        return state
    }()

    private static let popUpMenuState: LookMenuState = {
        let entries = MenuModel.entries([["Formal", "Informal", "Short"].map { .item(.init(title: $0, isChecked: $0 == "Informal")) }])
        let state = LookMenuState(entries: entries)
        state.highlighted = 1
        state.width = 160
        return state
    }()

    private func row(_ name: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .center, spacing: DesignScale.l) {
            Text(verbatim: name).font(.look(.caption)).foregroundStyle(.look(.textSecondary)).frame(width: 130, alignment: .leading)
            content()
        }
    }

    /// At rest, under the pointer, pressed, with the keyboard, and off.
    private func states(_ kind: LookButtonKind, @ViewBuilder label: @escaping () -> some View) -> some View {
        HStack(spacing: DesignScale.l) {
            LookButtonFace(kind: kind, label: label)
            LookButtonFace(kind: kind, hovered: true, label: label)
            LookButtonFace(kind: kind, pressed: true, label: label)
            LookButtonFace(kind: kind, label: label).focusRing(true, always: true)
            LookButtonFace(kind: kind, label: label).disabled(true)
        }
    }
}
#endif
