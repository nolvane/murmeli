import AppKit
import SwiftUI

/// The settings window: panes switched from the toolbar, the window sized to each pane, titled after
/// the pane shown, and opening again on the pane you used last.
@MainActor
final class SettingsWindowController {

    enum Pane: String, CaseIterable {
        case general, dictation, languages, dictionary, history, about

        var title: String {
            switch self {
            case .general: return String(localized: "General")
            case .dictation: return String(localized: "Dictation")
            case .languages: return String(localized: "Languages")
            case .dictionary: return String(localized: "Dictionary")
            case .history: return String(localized: "History")
            case .about: return String(localized: "About")
            }
        }

        var symbol: String {
            switch self {
            case .general: return "gearshape"
            case .dictation: return "mic"
            case .languages: return "globe"
            case .dictionary: return "character.book.closed"
            case .history: return "clock.arrow.circlepath"
            case .about: return "info.circle"
            }
        }
    }

    private(set) var window: NSWindow?
    private var tabs: PaneTabViewController?
    private let defaults: UserDefaults
    private let makePane: (Pane) -> AnyView

    init(defaults: UserDefaults = .standard, makePane: @escaping (Pane) -> AnyView) {
        self.defaults = defaults
        self.makePane = makePane
    }

    func show(_ pane: Pane? = nil) {
        if window == nil { build() }
        if let pane, let index = Pane.allCases.firstIndex(of: pane) {
            tabs?.selectedTabViewItemIndex = index
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func build() {
        let tabs = PaneTabViewController()
        tabs.defaults = defaults
        tabs.tabStyle = .toolbar
        tabs.transitionOptions = [.crossfade, .allowUserInteraction]
        for pane in Pane.allCases {
            let hosting = NSHostingController(rootView: makePane(pane))
            hosting.sizingOptions = [.preferredContentSize]
            hosting.title = pane.title
            let item = NSTabViewItem(viewController: hosting)
            item.label = pane.title
            item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: pane.title)
            item.identifier = pane.rawValue
            tabs.addTabViewItem(item)
        }

        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        tabs.selectedTabViewItemIndex = tabs.lastIndex
        tabs.fitWindow(animated: false)
        window.center()
        self.tabs = tabs
        self.window = window
    }
}

/// Keeps the window as tall as the pane and remembers the pane.
private final class PaneTabViewController: NSTabViewController {
    private static let key = "settings.lastPane"
    var defaults = UserDefaults.standard

    var lastIndex: Int {
        let index = defaults.integer(forKey: Self.key)
        return SettingsWindowController.Pane.allCases.indices.contains(index) ? index : 0
    }

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        defaults.set(selectedTabViewItemIndex, forKey: Self.key)
        fitWindow(animated: view.window?.isVisible == true)
    }

    override func preferredContentSizeDidChange(for viewController: NSViewController) {
        super.preferredContentSizeDidChange(for: viewController)
        if viewController == tabViewItems[safe: selectedTabViewItemIndex]?.viewController {
            fitWindow(animated: view.window?.isVisible == true)
        }
    }

    /// Resizes the window to the selected pane, keeping its top edge in place.
    func fitWindow(animated: Bool) {
        guard let window = view.window,
              let pane = tabViewItems[safe: selectedTabViewItemIndex]?.viewController
        else { return }
        var size = pane.preferredContentSize
        if size.height < 1 { size = pane.view.fittingSize }
        guard size.height >= 1 else { return }
        let contentRect = NSRect(origin: .zero, size: size)
        var frame = window.frameRect(forContentRect: contentRect)
        frame.origin.x = window.frame.minX
        frame.origin.y = window.frame.maxY - frame.height
        window.setFrame(frame, display: true, animate: animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
