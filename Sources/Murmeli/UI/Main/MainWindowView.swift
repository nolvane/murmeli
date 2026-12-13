import MurmeliKit
import SwiftUI

/// The main window's sections (#118, D-54; Dictionary #169, D-86) and the settings pages (#181, D-93).
enum MainSection: String, CaseIterable, Identifiable {
    case history, notes, dictionary, statistics
    // The settings pages, after a divider in the same sidebar (#181, D-93); named like their panes.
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

/// One window for history, notes, the dictionary and statistics (#118, D-54; #169), and the settings (#181, D-93),
/// opened from the menu bar menu.
struct MainWindowView: View {
    @ObservedObject var model: MainWindowModel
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
    /// Opens Settings → General at Sync between Macs, where the dictionary's folder is chosen (#169).
    var openFolderSettings: () -> Void = {}

    static let size = NSSize(width: 840, height: 640)
    /// Wide enough for the sidebar at its widest and a settings page (#181).
    static let minimumSize = NSSize(width: sidebarMaximum + SettingsPageWidth.value, height: 420)
    static let sidebarMaximum: CGFloat = 210

    var body: some View {
        NavigationSplitView {
            List(selection: guardedSection) {
                Section {
                    ForEach(MainSection.app) { row($0) }
                }
                // The settings pages after a thin divider (#181, D-93).
                Section {
                    ForEach(MainSection.settings) { row($0) }
                } header: {
                    // A header row is laid out across, so a plain divider would stand upright.
                    Rectangle().fill(Color(nsColor: .separatorColor)).frame(maxWidth: .infinity).frame(height: 1)
                        .padding(.vertical, DesignScale.s)
                        .accessibilityHidden(true)
                }
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: Self.sidebarMaximum)
        } detail: {
            detail
        }
    }

    private func row(_ section: MainSection) -> some View {
        Label(section.title, systemImage: section.systemImage)
            .tag(section)
            .uiProbe("main.section", item: section.rawValue)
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
                .ignoresSafeArea(edges: .top)
        case .history:
            HistoryView(history: history, settings: settings, copy: copy)
        case .notes:
            NotesView(notes: notes, openSettings: { guardedSection.wrappedValue = .dictation })
        case .dictionary:
            DictionaryPane(settings: settings, dictionaryStore: dictionaryStore, corrections: corrections, stats: stats,
                           openFolderSettings: openFolderSettings)
                .uiProbe("main.dictionary")
        case .statistics:
            StatisticsPane(settings: settings, stats: stats)
                .uiProbe("main.statistics")
        default:
            EmptyView()
        }
    }
}
