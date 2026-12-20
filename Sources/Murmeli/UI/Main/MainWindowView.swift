import Combine
import MurmeliKit
import SwiftUI

/// The main window's sections (#118, D-54; Dictionary #169, D-86) and the settings pages (#181, D-93; their own
/// view, #197, D-101).
enum MainSection: String, CaseIterable, Identifiable {
    case history, notes, meetings, dictionary, statistics
    // The settings pages, in the settings' own sidebar (#197, D-101); named like their panes.
    case general, dictation, languages, rewriting, about

    var id: String { rawValue }

    /// The app's own sections, first in the sidebar.
    static let app: [MainSection] = [.history, .notes, .meetings, .dictionary, .statistics]
    /// The settings pages, after the divider.
    static let settings: [MainSection] = SettingsWindowController.Pane.allCases.map { MainSection($0) }

    init(_ pane: SettingsWindowController.Pane) {
        self = MainSection(rawValue: pane.rawValue) ?? .general
    }

    /// The settings pane this section shows, nil for History, Notes, Meetings, Dictionary and Statistics.
    var pane: SettingsWindowController.Pane? { SettingsWindowController.Pane(rawValue: rawValue) }

    var title: String {
        switch self {
        case .history: return String(localized: "History")
        case .notes: return String(localized: "Notes")
        case .meetings: return String(localized: "Meetings")
        case .dictionary: return String(localized: "Dictionary")
        case .statistics: return String(localized: "Statistics")
        default: return pane?.title ?? rawValue
        }
    }

    var systemImage: String {
        switch self {
        case .history: return "clock.arrow.circlepath"
        case .notes: return "note.text"
        case .meetings: return "person.2"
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

/// One window for history, notes, meetings (#240, D-122), the dictionary and statistics (#118, D-54; #169), and the settings as its own view
/// (#181, D-93; #197, D-101), opened from the menu bar menu.
struct MainWindowView: View {
    @ObservedObject var model: MainWindowModel
    /// Which sidebar's rows have the keyboard: the selected one then gets a stronger ground, only when the keyboard was used
    /// last (#214, D-109). One value per sidebar: with one for both, the rows that go could take it from the ones that come.
    @FocusState private var focusedRows: SidebarRows?
    private enum SidebarRows { case app, settings }
    @ObservedObject private var input = LastInput.shared
    @ObservedObject var history: HistoryStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var stats: StatsStore
    @ObservedObject var notes: NotesList
    /// The Meetings page's Record meeting… and Stop meeting (#240).
    let meetingAction: MeetingAction
    @ObservedObject var dictionaryStore: DictionaryStore
    /// Words from corrections, for their marks in the dictionary (#77).
    @ObservedObject var corrections: CorrectionStore
    let copy: (String) -> Void
    /// The settings pages, shown in the detail for a settings section (#181).
    let settingsPages: SettingsWindowController

    /// Room for the notes list at its default width beside a wider note (#276, D-137); `fit` (D-50) shrinks it on a smaller screen.
    static let size = NSSize(width: 1_200, height: 760)
    /// Wide enough for the sidebar and a settings page (#181).
    static let minimumSize = NSSize(width: DesignScale.sidebarWidth + 1 + SettingsPageWidth.smallest, height: 420)

    var body: some View {
        // Two flat columns up to the window's top instead of a split view (#214, D-109): macOS's sidebar lets the desktop
        // picture through, and its title bar put a gray band over the page.
        HStack(spacing: 0) {
            sidebar
                .frame(width: DesignScale.sidebarWidth)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(.look(.surfaceWindow))
            Rectangle().fill(.look(.separator)).frame(width: 1).accessibilityHidden(true)
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.look(.surfaceContent))
        }
        .ignoresSafeArea(edges: .top)
    }

    /// The app's sections, with Settings alone at the bottom; Settings switch the sidebar to their own pages, with the way
    /// back and the search on top (#197, D-101). Rows of our own instead of a sidebar list, whose selection is a full
    /// accent fill with white text (#181, D-96).
    private var sidebar: some View {
        VStack(spacing: 0) {
            // The window's buttons; its empty part moves the window.
            WindowDragArea().frame(height: DesignScale.sidebarTop)
            if inSettings {
                backButton
                // Esc from anywhere in the settings: clears a typed search first, then goes back. A shortcut being
                // recorded takes its keys before the window (ShortcutRecorder's monitor), a sheet is its own window.
                Button(action: {
                    if SettingsSearch.isEmpty(model.searchQuery) { goBack() } else { model.searchQuery = "" }
                }, label: { Color.clear })
                // A style that draws nothing for an empty label would also lose the shortcut.
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
                searchField
                if SettingsSearch.isEmpty(model.searchQuery) {
                    sections(MainSection.settings, .settings)
                } else {
                    results
                }
                Spacer(minLength: 0)
            } else {
                sections(MainSection.app, .app)
                Spacer(minLength: 0)
                settingsRow
            }
        }
        .padding(.horizontal, DesignScale.s)
        .murmeliLook()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Sidebar"))
        // The rows have the keyboard when the window opens, not the settings' search, and the other sidebar's rows take it from
        // the old ones.
        .onAppear { DispatchQueue.main.async { focusedRows = shownRows } }
        .onChange(of: inSettings) { _, _ in DispatchQueue.main.async { focusedRows = shownRows } }
        // A closed window opens on the sections, not on an old search.
        .onDisappear { model.searchQuery = "" }
    }

    /// Whether the window shows the settings (#197, D-101): any settings page.
    private var inSettings: Bool { model.section?.pane != nil }
    private var shownRows: SidebarRows { inSettings ? .settings : .app }

    /// "‹ Murmeli": back to the app section shown before the settings, also with ⌘[ and Esc.
    private var backButton: some View {
        SidebarRow(action: goBack) {
            SidebarLabel(title: AppInfo.name, symbol: "chevron.left", quiet: true)
        }
        .keyboardShortcut("[", modifiers: .command)
        .accessibilityLabel(Text("Back to \(AppInfo.name)"))
        .uiProbe("main.back")
        .uiProbeFrame("main.back.frame", item: "back")
    }

    /// Settings, alone at the bottom of the app's sidebar: opens the settings on General.
    private var settingsRow: some View {
        SidebarRow(action: { guardedSection.wrappedValue = .general }) {
            SidebarLabel(title: String(localized: "Settings"), symbol: "gearshape")
        }
        .padding(.bottom, DesignScale.m)
        .uiProbe("main.settings")
        .uiProbeFrame("main.settings.frame", item: "settings")
    }

    private func goBack() {
        guard inSettings else { return }
        guardedSection.wrappedValue = model.lastAppSection
    }

    /// The search field at the sidebar's top: it finds every setting by its row's title (#181, D-97).
    private var searchField: some View {
        LookSearchField(prompt: "Search settings", text: $model.searchQuery)
            .onExitCommand { model.searchQuery = "" }
            // Return opens the highlighted result. In the field, the arrow keys move through the results while
            // something is typed, and through the sections, as in the sidebar itself, while nothing is.
            .onSubmit { openHighlighted() }
            .onKeyPress(.downArrow) { SettingsSearch.isEmpty(model.searchQuery) ? step(by: 1) : moveHighlight(1) }
            .onKeyPress(.upArrow) { SettingsSearch.isEmpty(model.searchQuery) ? step(by: -1) : moveHighlight(-1) }
            .uiProbeValue("main.search.query", value: model.searchQuery)
            .padding(.vertical, DesignScale.s)
            .uiProbe("main.search")
    }

    /// The settings matching the search, each with its page; choosing one opens the page with the row in view.
    private var results: some View {
        let found = SettingsItem.matching(model.searchQuery)
        return VStack(alignment: .leading, spacing: 2) {
            if found.isEmpty {
                Text("No settings found")
                    .foregroundStyle(.look(.textSecondary))
                    .padding(.horizontal, 10)
                    .frame(minHeight: DesignScale.sidebarRow)
                    .uiProbe("main.search.none")
            }
            ForEach(Array(found.enumerated()), id: \.element) { index, item in
                // Chosen is the result Return opens; the arrow keys in the search field move through them.
                SidebarRow(chosen: index == model.searchHighlight, keyboard: input.isKeyboard, isTabStop: false, action: { open(item) }) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).lineLimit(2)
                        Text(item.section == item.pane.title ? item.pane.title : "\(item.pane.title) · \(item.section)")
                            .font(.look(.help))
                            .foregroundStyle(.look(.textSecondary))
                            .lineLimit(1)
                    }
                    .padding(.vertical, DesignScale.xs)
                }
                .uiProbe("main.search.result", item: item.rawValue)
                .uiProbeFrame("main.search.result.frame", item: item.rawValue)
                .uiProbeValue("main.search.ground.\(item.rawValue)", value: ground(chosen: index == model.searchHighlight, keyboard: input.isKeyboard))
            }
        }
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

    /// The rows of the shown sidebar: the app's sections, or the settings pages (#197, D-101). One stop for Tab.
    private func sections(_ shown: [MainSection], _ rows: SidebarRows) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(shown) { row($0) }
        }
        .focusable()
        .focused($focusedRows, equals: rows)
        // The sidebar has the keyboard when the window opens, as the list had; its selected row gets a stronger ground
        // once the arrow keys are used.
        .defaultFocus($focusedRows, rows)
        .focusEffectDisabled()
        // The arrow keys move through the sections, as in a sidebar list.
        .onKeyPress(.downArrow) { step(by: 1) }
        .onKeyPress(.upArrow) { step(by: -1) }
    }

    private func row(_ section: MainSection) -> some View {
        let chosen = model.section == section, keyboard = focusedRows != nil && input.isKeyboard
        return SidebarRow(chosen: chosen, keyboard: keyboard, isTabStop: false, action: {
            guardedSection.wrappedValue = section
            // The arrow keys go on from the row you clicked, as in a sidebar list; a note you can't leave keeps them.
            if model.section == section { focusedRows = shownRows }
        }) {
            SidebarLabel(title: section.title, symbol: section.systemImage, chosen: chosen, beta: section == .meetings)
        }
        .uiProbe("main.section", item: section.rawValue)
        .uiProbeFrame("main.section.frame", item: section.rawValue)
        .uiProbeValue("main.section.ground.\(section.rawValue)", value: ground(chosen: chosen, keyboard: keyboard))
    }

    /// A row's ground for the UI checks: "none", "light" or "strong".
    private func ground(chosen: Bool, keyboard: Bool) -> String {
        switch RowGround.color(selected: chosen, hovered: false, keyboard: keyboard) {
        case .accentSoft: return "light"
        case .accentSoftStrong: return "strong"
        default: return "none"
        }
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
    /// Notes or Meetings is left only once an unsaved note was saved or dropped.
    static func sectionChange(from current: MainSection?, to new: MainSection?,
                              mayLeave: () -> Bool) -> MainSection? {
        guard let new, new != current else { return nil }
        if current == .notes || current == .meetings, !mayLeave() { return nil }
        return new
    }

    @ViewBuilder
    private var detail: some View {
        switch model.section ?? .history {
        case let section where section.pane != nil:
            // One view for every settings page, so switching between them keeps the pages in place.
            SettingsDetail(controller: settingsPages, pane: section.pane ?? .general)
                .ignoresSafeArea(edges: .top)
        case .history:
            HistoryView(history: history, settings: settings, copy: copy)
        case .notes:
            NotesView(notes: notes, settings: settings, kind: .notes, meetingAction: meetingAction,
                      openSettings: { guardedSection.wrappedValue = .general })
        case .meetings:
            NotesView(notes: notes, settings: settings, kind: .meetings, meetingAction: meetingAction,
                      openSettings: { guardedSection.wrappedValue = .general })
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

/// The main window's title (#197, D-101; #214, D-109): never drawn, since every page has its name in its header, but set to
/// the shown section for VoiceOver and the Window menu.
@MainActor
enum MainWindowChrome {
    static func apply(_ section: MainSection?, to window: NSWindow?) {
        let section = section ?? .history
        window?.title = section.pane == nil ? section.title : String(localized: "Settings")
    }

    /// Keeps the window's title on the shown section, also when the window is shown again; the app and the checks share
    /// it.
    static func follow(_ model: MainWindowModel, in controller: HostingWindowController<MainWindowView>) -> AnyCancellable {
        controller.didShow = { [weak model] window in apply(model?.section, to: window) }
        return model.$section.sink { [weak controller] section in
            apply(section, to: controller?.window)
        }
    }
}
