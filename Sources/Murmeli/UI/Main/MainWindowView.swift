import Combine
import MurmeliKit
import SwiftUI

/// The main window's sections (#118, D-54; Dictionary #169, D-86) and the settings pages (#181, D-93; their own
/// view, #197, D-101).
enum MainSection: String, CaseIterable, Identifiable {
    case history, notes, dictionary, statistics
    // The settings pages, in the settings' own sidebar (#197, D-101); named like their panes.
    case general, dictation, languages, rewriting, about

    var id: String { rawValue }

    /// The app's own sections, first in the sidebar.
    static let app: [MainSection] = [.history, .notes, .dictionary, .statistics]
    /// The settings pages, after the divider.
    static let settings: [MainSection] = SettingsWindowController.Pane.allCases.map { MainSection($0) }

    init(_ pane: SettingsWindowController.Pane) {
        self = MainSection(rawValue: pane.rawValue) ?? .general
    }

    /// The settings pane this section shows, nil for History, Notes, Dictionary and Statistics.
    var pane: SettingsWindowController.Pane? { SettingsWindowController.Pane(rawValue: rawValue) }

    var title: String {
        switch self {
        case .history: return String(localized: "History")
        case .notes: return String(localized: "Notes")
        case .dictionary: return String(localized: "Dictionary")
        case .statistics: return String(localized: "Statistics")
        default: return pane?.title ?? rawValue
        }
    }

    var systemImage: String {
        switch self {
        case .history: return "clock.arrow.circlepath"
        case .notes: return "note.text"
        case .dictionary: return "character.book.closed"
        case .statistics: return "chart.bar"
        default: return pane?.symbol ?? "gearshape"
        }
    }
}

/// Which section the main window shows, stored by name like the settings window's last pane.
@MainActor
final class MainWindowModel: ObservableObject {
    static let lastSectionKey = "main.lastSection"
    private let defaults: UserDefaults

    /// What is typed in the sidebar's search field (#181, D-97); not kept between launches.
    @Published var searchQuery = "" {
        didSet { if searchQuery != oldValue { searchHighlight = 0 } }
    }
    /// The result Return opens, moved with the arrow keys while something is typed.
    @Published var searchHighlight = 0
    /// The Dictionary's list (#198, AC2): kept across sections while Murmeli runs, not between launches.
    @Published var dictionaryKind: DictionaryKind = .words

    @Published var section: MainSection? {
        didSet {
            // A click on empty sidebar space keeps the section shown and highlighted.
            guard let section else {
                // After the view update that cleared it, so SwiftUI sees the change.
                DispatchQueue.main.async { [weak self] in
                    if let self, self.section == nil { self.section = oldValue }
                }
                return
            }
            // Only the app's sections are kept for next time: Settings open on General (D-90).
            if section.pane == nil { defaults.set(section.rawValue, forKey: Self.lastSectionKey) }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        section = Self.lastAppSection(defaults)
    }

    /// The app section used last, for a window opened from closed with no section asked for.
    var lastAppSection: MainSection { Self.lastAppSection(defaults) }

    private static func lastAppSection(_ defaults: UserDefaults) -> MainSection {
        defaults.string(forKey: lastSectionKey).flatMap(MainSection.init(rawValue:)).flatMap { $0.pane == nil ? $0 : nil }
            ?? .history
    }
}

/// One window for history, notes, the dictionary and statistics (#118, D-54; #169), and the settings as its own view
/// (#181, D-93; #197, D-101), opened from the menu bar menu.
struct MainWindowView: View {
    @ObservedObject var model: MainWindowModel
    /// Whether the sidebar has the keyboard: its selected row then shows a focus ring (#181, D-96).
    @FocusState private var sidebarFocused: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    @ObservedObject var history: HistoryStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var stats: StatsStore
    @ObservedObject var notes: NotesList
    @ObservedObject var dictionaryStore: DictionaryStore
    /// Words from corrections, for their marks in the dictionary (#77).
    @ObservedObject var corrections: CorrectionStore
    let copy: (String) -> Void
    /// The settings pages, shown in the detail for a settings section (#181).
    let settingsPages: SettingsWindowController

    static let size = NSSize(width: 840, height: 640)
    /// Wide enough for the sidebar at its widest and a settings page (#181).
    static let minimumSize = NSSize(width: sidebarMaximum + SettingsPageWidth.value, height: 420)
    static let sidebarMaximum: CGFloat = 210

    var body: some View {
        NavigationSplitView {
            // Rows of our own instead of a sidebar list: the list's selection is a full accent fill with white text,
            // and the owner chose a light indigo tint with the text as it is (#181, D-96).
            // The app's sections, with Settings alone at the bottom; Settings switch the sidebar to their own pages,
            // with the way back and the search on top (#197, D-101).
            VStack(spacing: 0) {
                if inSettings {
                    backButton
                    // Esc from anywhere in the settings: clears a typed search first, then goes back. A shortcut being
                    // recorded takes its keys before the window (ShortcutRecorder's monitor), a sheet is its own window.
                    Button(action: {
                        if SettingsSearch.isEmpty(model.searchQuery) { goBack() } else { model.searchQuery = "" }
                    }, label: { EmptyView() })
                    .keyboardShortcut(.cancelAction)
                    .frame(width: 0, height: 0)
                    .opacity(0)
                    .accessibilityHidden(true)
                    searchField
                    if SettingsSearch.isEmpty(model.searchQuery) {
                        sections(MainSection.settings)
                    } else {
                        results
                    }
                    Spacer(minLength: 0)
                } else {
                    sections(MainSection.app)
                    Spacer(minLength: 0)
                    settingsRow
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Sidebar"))
            // A closed window opens on the sections, not on an old search.
            .onDisappear { model.searchQuery = "" }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: Self.sidebarMaximum)
        } detail: {
            detail
        }
    }

    /// Whether the window shows the settings (#197, D-101): any settings page.
    private var inSettings: Bool { model.section?.pane != nil }

    /// "‹ Murmeli": back to the app section shown before the settings, also with ⌘[ and Esc.
    private var backButton: some View {
        Button {
            goBack()
        } label: {
            Label {
                Text(verbatim: AppInfo.name)
            } icon: {
                Image(systemName: "chevron.left").frame(width: 20)
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 5)
            .padding(.horizontal, DesignScale.s)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("[", modifiers: .command)
        .accessibilityLabel(Text("Back to \(AppInfo.name)"))
        .padding(.horizontal, DesignScale.s)
        .padding(.top, DesignScale.xs)
        .uiProbe("main.back")
        .uiProbeFrame("main.back.frame", item: "back")
    }

    /// Settings, alone at the bottom of the app's sidebar: opens the settings on General.
    private var settingsRow: some View {
        Button {
            guardedSection.wrappedValue = .general
        } label: {
            Label {
                Text("Settings")
            } icon: {
                Image(systemName: "gearshape").foregroundStyle(Color.secondary).frame(width: 20)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 5)
            .padding(.horizontal, DesignScale.s)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, DesignScale.s)
        .padding(.bottom, DesignScale.s)
        .uiProbe("main.settings")
        .uiProbeFrame("main.settings.frame", item: "settings")
    }

    private func goBack() {
        guard inSettings else { return }
        guardedSection.wrappedValue = model.lastAppSection
    }

    /// The search field at the sidebar's top: it finds every setting by its row's title (#181, D-97).
    private var searchField: some View {
        HStack(spacing: DesignScale.xs) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Search settings", text: $model.searchQuery)
                .textFieldStyle(.plain)
                .onExitCommand { model.searchQuery = "" }
                // Return opens the highlighted result. In the field, the arrow keys move through the results while
                // something is typed, and through the sections, as in the sidebar itself, while nothing is.
                .onSubmit { openHighlighted() }
                .onKeyPress(.downArrow) { SettingsSearch.isEmpty(model.searchQuery) ? step(by: 1) : moveHighlight(1) }
                .onKeyPress(.upArrow) { SettingsSearch.isEmpty(model.searchQuery) ? step(by: -1) : moveHighlight(-1) }
                .uiProbeValue("main.search.query", value: model.searchQuery)
            if !model.searchQuery.isEmpty {
                Button {
                    model.searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Clear"))
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, DesignScale.s)
        .background(RoundedRectangle(cornerRadius: DesignScale.controlRadius, style: .continuous)
            .fill(Color(nsColor: .quaternaryLabelColor).opacity(0.5)))
        .padding(.horizontal, DesignScale.s)
        .padding(.top, DesignScale.xs)
        .padding(.bottom, DesignScale.s)
        .uiProbe("main.search")
    }

    /// The settings matching the search, each with its page; choosing one opens the page with the row in view.
    private var results: some View {
        let found = SettingsItem.matching(model.searchQuery)
        return VStack(alignment: .leading, spacing: 2) {
            if found.isEmpty {
                Text("No settings found")
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, DesignScale.s)
                    .padding(.vertical, 5)
                    .uiProbe("main.search.none")
            }
            ForEach(Array(found.enumerated()), id: \.element) { index, item in
                Button {
                    open(item)
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).lineLimit(2)
                        Text(item.section == item.pane.title ? item.pane.title : "\(item.pane.title) · \(item.section)")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                    .padding(.horizontal, DesignScale.s)
                    .contentShape(Rectangle())
                    .background {
                        // The result Return opens, in the sidebar's light tint.
                        if index == model.searchHighlight {
                            RoundedRectangle(cornerRadius: DesignScale.controlRadius, style: .continuous)
                                .fill(Color.accentColor.opacity(contrast == .increased ? SidebarTint.increasedOpacity
                                                                                        : SidebarTint.opacity))
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(index == model.searchHighlight ? .isSelected : [])
                .uiProbe("main.search.result", item: item.rawValue)
                .uiProbeFrame("main.search.result.frame", item: item.rawValue)
            }
        }
        .padding(.horizontal, DesignScale.s)
    }

    /// Opens a result's page and, once it shows, its row; nothing happens to the row when the section stays (an unsaved
    /// note kept).
    private func open(_ item: SettingsItem) {
        let shown = model.section == MainSection(item.pane)
        guardedSection.wrappedValue = MainSection(item.pane)
        guard model.section == MainSection(item.pane) else { return }
        settingsPages.reveal(item, pageShown: shown)
    }

    private func openHighlighted() {
        let found = SettingsItem.matching(model.searchQuery)
        guard found.indices.contains(model.searchHighlight) else { return }
        open(found[model.searchHighlight])
    }

    private func moveHighlight(_ offset: Int) -> KeyPress.Result {
        let count = SettingsItem.matching(model.searchQuery).count
        guard count > 0 else { return .handled }
        model.searchHighlight = min(max(model.searchHighlight + offset, 0), count - 1)
        return .handled
    }

    /// The rows of the shown sidebar: the app's sections, or the settings pages (#197, D-101).
    private func sections(_ shown: [MainSection]) -> some View {
        VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(shown) { row($0) }
                }
                .padding(.horizontal, DesignScale.s)
                .padding(.vertical, DesignScale.xs)
            }
            .focusable()
            .focused($sidebarFocused)
            // The sidebar has the keyboard when the window opens, as the list had; its ring is on the selected row.
            .defaultFocus($sidebarFocused, true)
            .focusEffectDisabled()
            // The arrow keys move through the sections, as in a sidebar list.
            .onKeyPress(.downArrow) { step(by: 1) }
            .onKeyPress(.upArrow) { step(by: -1) }
    }

    private func row(_ section: MainSection) -> some View {
        let selected = model.section == section
        return Button {
            guardedSection.wrappedValue = section
        } label: {
            Label {
                Text(section.title)
            } icon: {
                Image(systemName: section.systemImage)
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    // One width for every icon, so the titles line up.
                    .frame(width: 20)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 5)
            .padding(.horizontal, DesignScale.s)
            .contentShape(Rectangle())
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: DesignScale.controlRadius, style: .continuous)
                        .fill(Color.accentColor.opacity(contrast == .increased ? SidebarTint.increasedOpacity
                                                                                : SidebarTint.opacity))
                }
            }
            .overlay {
                // Where the arrow keys go: a focus ring on the selected row while the sidebar has the keyboard, and a
                // plain edge with Increase Contrast.
                if selected && (sidebarFocused || contrast == .increased) {
                    RoundedRectangle(cornerRadius: DesignScale.controlRadius, style: .continuous)
                        .strokeBorder(sidebarFocused ? Color(nsColor: .keyboardFocusIndicatorColor) : Color.accentColor,
                                      lineWidth: sidebarFocused ? 3 : 1)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .uiProbe("main.section", item: section.rawValue)
        .uiProbeFrame("main.section.frame", item: section.rawValue)
        .uiProbeValue("main.section.tinted.\(section.rawValue)", value: selected ? "yes" : "no")
    }

    /// The section above or below the shown one, for the arrow keys.
    private func step(by offset: Int) -> KeyPress.Result {
        // Only through the shown sidebar's rows: the arrows never switch between the app and the settings (#197).
        let all = inSettings ? MainSection.settings : MainSection.app
        guard let current = model.section, let index = all.firstIndex(of: current) else { return .ignored }
        let next = index + offset
        guard all.indices.contains(next) else { return .handled }
        guardedSection.wrappedValue = all[next]
        return .handled
    }

    /// Leaving Notes with an unsaved note asks first (#147, AC10).
    private var guardedSection: Binding<MainSection?> {
        Binding(
            get: { model.section },
            set: { new in
                guard let next = Self.sectionChange(from: model.section, to: new, mayLeave: notes.detail.mayLeave) else {
                    // The sidebar shows the section again; it, and a note being edited, never left it.
                    model.objectWillChange.send()
                    return
                }
                model.section = next
            })
    }

    /// The section a sidebar click leads to, or nil to stay: a click that deselects never empties the window, and
    /// Notes is left only once an unsaved note was saved or dropped.
    static func sectionChange(from current: MainSection?, to new: MainSection?,
                              mayLeave: () -> Bool) -> MainSection? {
        guard let new, new != current else { return nil }
        if current == .notes, !mayLeave() { return nil }
        return new
    }

    @ViewBuilder
    private var detail: some View {
        switch model.section ?? .history {
        case let section where section.pane != nil:
            // One view for every settings page, so switching between them keeps the pages in place.
            SettingsDetail(controller: settingsPages, pane: section.pane ?? .general)
                // A white page up to the window's top edge, as the design system draws it (#197, D-101).
                .background(Color(nsColor: .textBackgroundColor).ignoresSafeArea())
                .ignoresSafeArea(edges: .top)
        case .history:
            HistoryView(history: history, settings: settings, copy: copy)
        case .notes:
            NotesView(notes: notes, settings: settings, openSettings: { guardedSection.wrappedValue = .dictation })
        case .dictionary:
            DictionaryPane(settings: settings, dictionaryStore: dictionaryStore, corrections: corrections, stats: stats,
                           kind: $model.dictionaryKind)
                .uiProbe("main.dictionary")
        case .statistics:
            StatisticsPane(settings: settings, stats: stats)
                .uiProbe("main.statistics")
        default:
            EmptyView()
        }
    }
}

/// The selected sidebar row's light indigo (#181, D-96): the accent color at this opacity, light and dark.
enum SidebarTint {
    static let opacity = 0.16
    /// With Increase Contrast, together with an edge in the accent color.
    static let increasedOpacity = 0.3
}

/// The main window's title bar for the shown section (#197, D-101): an app section's name as the title, right of the
/// sidebar; the settings without a title and with a clear title bar, so their white page reaches the top.
@MainActor
enum MainWindowChrome {
    static func apply(_ section: MainSection?, to window: NSWindow?) {
        guard let window else { return }
        let section = section ?? .history
        if section.pane == nil {
            window.title = section.title
            window.titleVisibility = .visible
            window.titlebarAppearsTransparent = false
        } else {
            window.title = String(localized: "Settings")
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
        }
    }

    /// Keeps the window's title bar on the shown section, also when the window is shown again; the app and the checks
    /// share it.
    static func follow(_ model: MainWindowModel, in controller: HostingWindowController<MainWindowView>) -> AnyCancellable {
        controller.didShow = { [weak model] window in apply(model?.section, to: window) }
        return model.$section.sink { [weak controller] section in
            apply(section, to: controller?.window)
        }
    }
}
