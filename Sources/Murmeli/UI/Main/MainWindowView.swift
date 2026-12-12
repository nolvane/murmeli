import MurmeliKit
import SwiftUI

/// The main window's sections (#118, D-54; Dictionary #169, D-86). Settings stay their own window.
enum MainSection: String, CaseIterable, Identifiable {
    case history, notes, dictionary, statistics

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .history: return "History"
        case .notes: return "Notes"
        case .dictionary: return "Dictionary"
        case .statistics: return "Statistics"
        }
    }

    var systemImage: String {
        switch self {
        case .history: return "clock.arrow.circlepath"
        case .notes: return "note.text"
        case .dictionary: return "character.book.closed"
        case .statistics: return "chart.bar"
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
            defaults.set(section.rawValue, forKey: Self.lastSectionKey)
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        section = defaults.string(forKey: Self.lastSectionKey).flatMap(MainSection.init(rawValue:)) ?? .history
    }
}

/// One window for history, notes, the dictionary and statistics (#118, D-54; #169), opened from the menu bar menu.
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
    /// Opens the settings window, at a pane when one is given.
    let openSettings: (SettingsWindowController.Pane?) -> Void
    /// Opens Settings → General at Sync between Macs, where the dictionary's folder is chosen (#169).
    var openFolderSettings: () -> Void = {}

    static let size = NSSize(width: 820, height: 620)
    static let minimumSize = NSSize(width: 720, height: 420)
    static let settingsButtonIdentifier = "main.settings"

    var body: some View {
        NavigationSplitView {
            List(MainSection.allCases, selection: guardedSection) { section in
                Label(section.title, systemImage: section.systemImage)
                    .tag(section)
                    .uiProbe("main.section", item: section.rawValue)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 260)
            .safeAreaInset(edge: .bottom) {
                Button {
                    openSettings(nil)
                } label: {
                    Label("Settings…", systemImage: "gearshape")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.borderless)
                .padding(.horizontal, DesignScale.l)
                .padding(.vertical, DesignScale.m)
                .uiProbe(Self.settingsButtonIdentifier)
            }
        } detail: {
            detail
        }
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
        case .history:
            HistoryView(history: history, settings: settings, copy: copy,
                        openSettings: { openSettings(.history) })
        case .notes:
            NotesView(notes: notes, openSettings: { openSettings(.dictation) })
        case .dictionary:
            DictionaryPane(settings: settings, dictionaryStore: dictionaryStore, corrections: corrections, stats: stats,
                           openFolderSettings: openFolderSettings)
                .uiProbe("main.dictionary")
        case .statistics:
            StatisticsPane(settings: settings, stats: stats)
                .uiProbe("main.statistics")
        }
    }
}
