import AppKit
import MurmeliKit
import SwiftUI

/// The settings pages (#157, D-70): one page per pane, each with its title. It opens on General, or on the pane asked
/// for (#182, D-90). In the app the pages are part of the main window, in its sidebar after History, Notes,
/// Meetings, Dictionary and Statistics (#181, D-93): `present` shows them there. Without `present` (`demo check`), the pages get
/// a window of their own with a sidebar of the panes, as before.
///
/// D-50: the window is never taller than the screen it is on, and every page scrolls in its own scroll view,
/// starting at its top. The window keeps one size while you switch (a sidebar window doesn't change height per
/// pane, as D-12's toolbar window did); you can drag it taller or shorter.
@MainActor
final class SettingsWindowController: NSObject {

    enum Pane: String, CaseIterable, Identifiable {
        // Dictionary (#169, D-86) and History (#182, D-90) are in the main window.
        case general, dictation, languages, rewriting, about

        var id: String { rawValue }

        var title: String {
            switch self {
            case .general: return String(localized: "General")
            case .dictation: return String(localized: "Dictation")
            case .languages: return String(localized: "Languages")
            case .rewriting: return String(localized: "Rewriting")
            case .about: return String(localized: "About")
            }
        }

        var symbol: String {
            switch self {
            case .general: return "gearshape"
            case .dictation: return "mic"
            case .languages: return "globe"
            case .rewriting: return "wand.and.stars"
            case .about: return "info.circle"
            }
        }
    }

    private var ownWindow: NSWindow?
    private var pages: PageContainer?
    /// Shows the main window at a settings page, activating the app or not (#181).
    var present: ((Pane, Bool) -> Void)?
    /// The main window, once it was made.
    var hostWindow: () -> NSWindow? = { nil }
    /// The settings page the main window shows, nil while it shows History, Notes, Meetings, Dictionary or Statistics.
    var hostPane: () -> Pane? = { nil }

    /// The window the pages are in: the main window in the app.
    var window: NSWindow? { present == nil ? ownWindow : hostWindow() }
    private let sidebar = SettingsSidebarModel()
    /// A smaller screen for `demo check` (D-50): the most the window's content may be, in points.
    static var heightLimitForChecks: CGFloat?
    /// The window's content height when the screen has room for it.
    static let preferredHeight: CGFloat = 640
    private let makePane: (Pane) -> AnyView

    init(makePane: @escaping (Pane) -> AnyView) {
        self.makePane = makePane
        super.init()
        sidebar.onSelect = { [weak self] pane in self?.select(pane) }
    }

    func show(_ pane: Pane? = nil) {
        show(pane, activating: true)
    }

    /// `activating: false` is for `demo check`, which must not take the keyboard from the app you use (#44).
    func show(_ pane: Pane?, activating: Bool) {
        if let present {
            // D-90 in one window: closed, or showing another section, it opens on General; on a settings page it
            // keeps that page, unless one is asked for.
            let open = (window as? PagedWindow).map { !$0.isClosed } ?? false
            present(pane ?? (open ? hostPane() : nil) ?? .general, activating)
            return
        }
        let opening = window == nil
        if opening { build() }
        // D-90: a window opened from closed starts on General; an open one (also minimized, or with the app hidden)
        // keeps its page unless one is asked for.
        let closed = opening || (window as? PagedWindow)?.isClosed == true
        if let pane {
            select(pane)
        } else if closed {
            select(.general)
        }
        (window as? PagedWindow)?.isClosed = false
        if let window {
            if window.isMiniaturized { window.deminiaturize(nil) }
            AppPresence.shared?.shown(window)
        }
        // macOS may decline to activate a background app; the window should still come to the front.
        if let window { WindowFront.bring(window, activating: activating) }
        pages?.fitToScreen()
        if opening, let window { WindowStage.center(window) }
    }

    /// D-19: allowing Accessibility in System Settings can leave the settings window on another desktop;
    /// bring it back while it is still open (a window the user closed stays closed). Also run by `demo check`.
    func accessibilityWasGranted() {
        guard let window, window.isVisible else { return }
        if present == nil { show() } else { WindowFront.bring(window, activating: true) }
    }

    /// The page shown, for `demo check`.
    var shownPage: PaneScrollView? {
        if present != nil, hostPane() == nil { return nil }
        return pages?.shown
    }
    /// The height the page shown needs at its width, for `demo check`.
    var shownPageHeight: CGFloat { pages?.neededHeight ?? 0 }
    /// The panes the sidebar lists, in order, for `demo check`.
    var sidebarPanes: [Pane] { sidebar.panes }
    /// The pane selected in the sidebar, for `demo check`.
    var selectedPane: Pane? { present == nil ? sidebar.selection : hostPane() }

    /// The pages, made once, for the main window's detail (#181).
    var pagesController: NSViewController { makePages() }

    /// A setting chosen in the sidebar's search, scrolled to once its page is shown (#181, D-97).
    private var revealWhenShown: SettingsItem?

    /// Scrolls to a setting and lights it up: at once when its page is already shown, else once it is.
    func reveal(_ item: SettingsItem, pageShown: Bool) {
        if pageShown, let page = pages?.shown {
            DispatchQueue.main.async { SettingsReveal.reveal(item, in: page.documentView) }
        } else {
            revealWhenShown = item
        }
    }

    /// Shows a pane's page in the pages, from its top when it changes.
    func showPage(_ pane: Pane) {
        guard let index = Pane.allCases.firstIndex(of: pane) else { return }
        let pages = makePages()
        pages.show(index)
        // A setting asked for on another page is dropped, never shown later.
        if let item = revealWhenShown, item.pane != pane { revealWhenShown = nil }
        if let item = revealWhenShown {
            revealWhenShown = nil
            // After the page's layout, which scrolls a newly shown page to its top.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                SettingsReveal.reveal(item, in: pages.shown?.documentView)
            }
        }
    }

    private func makePages() -> PageContainer {
        if let pages { return pages }
        let heights = PageHeights(), undo = UndoMessages()
        let pages = PageContainer(heights: heights, pages: Pane.allCases.enumerated().map { index, pane in
            let hosting = NSHostingController(rootView: AnyView(
                SettingsPage(onHeight: { heights.report(index, $0) }) { makePane(pane) }
                    .environment(\.undoMessages, undo)))
            hosting.sizingOptions = []
            return hosting
        }, titles: Pane.allCases.map(\.title), undo: undo)
        self.pages = pages
        return pages
    }

    private func build() {
        let pages = makePages()
        let sidebarController = NSHostingController(rootView: SettingsSidebar(model: sidebar))
        sidebarController.sizingOptions = []
        let split = NSSplitViewController()
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebarController)
        sidebarItem.canCollapse = false
        sidebarItem.minimumThickness = DesignScale.sidebarWidth
        sidebarItem.maximumThickness = DesignScale.sidebarWidth
        let pageItem = NSSplitViewItem(viewController: pages)
        split.addSplitViewItem(sidebarItem)
        split.addSplitViewItem(pageItem)

        // The standalone settings window (demo and previews) keeps the earlier width, so its checks for cut text stay as strict (#276).
        let width: CGFloat = 860
        let window = PagedWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: Self.preferredHeight),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.contentViewController = split
        window.shownPage = { [weak pages] in pages?.shown }
        window.setContentSize(NSSize(width: width, height: Self.preferredHeight))
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = String(localized: "Settings")
        window.contentMinSize = NSSize(width: MainWindowView.minimumSize.width, height: 240)
        window.delegate = pages
        window.collectionBehavior.insert(.fullScreenNone)
        window.isReleasedWhenClosed = false
        // D-19: showing the window brings it to the desktop you are on instead of switching to its old one.
        window.collectionBehavior.insert(.moveToActiveSpace)

        self.ownWindow = window
        WindowStage.center(window)
    }

    private func select(_ pane: Pane) {
        guard let pages, let index = Pane.allCases.firstIndex(of: pane) else { return }
        if sidebar.selection != pane { sidebar.selection = pane }
        pages.show(index)
    }
}

/// The sidebar's state: the panes and the one selected.
@MainActor
final class SettingsSidebarModel: ObservableObject {
    let panes = SettingsWindowController.Pane.allCases
    var onSelect: (SettingsWindowController.Pane) -> Void = { _ in }

    @Published var selection: SettingsWindowController.Pane? {
        didSet {
            // A click on empty sidebar space keeps the pane shown and highlighted, as in the main window.
            guard let selection else {
                DispatchQueue.main.async { [weak self] in
                    if let self, self.selection == nil { self.selection = oldValue }
                }
                return
            }
            if selection != oldValue { onSelect(selection) }
        }
    }
}

/// The panes with their symbols, a standard sidebar list like the main window's (#157 AC5).
struct SettingsSidebar: View {
    @ObservedObject var model: SettingsSidebarModel

    var body: some View {
        List(selection: $model.selection) {
            ForEach(model.panes) { pane in
                Label(pane.title, systemImage: pane.symbol)
                    .tag(pane)
                    .uiProbe("settings.sidebar", item: pane.rawValue)
            }
        }
        .listStyle(.sidebar)
    }
}

enum SettingsPageWidth {
    /// The narrowest a page gets, in the smallest window: the rows shrink with it (#215, D-111; #232, D-121).
    static let smallest: CGFloat = 596
}

/// A settings page's name, in the header every page has (#214, D-109; #215, D-111); the page scrolls beneath it.
@MainActor
final class SettingsHeaderModel: ObservableObject {
    @Published var title = ""
    @Published var scrolled = false
}

struct SettingsPageHeader: View {
    @ObservedObject var model: SettingsHeaderModel
    static let height = DesignScale.headerTop + DesignScale.controlHeight + DesignScale.l

    var body: some View {
        PageHeader(model.title, scrolled: model.scrolled) { EmptyView() }
            // Not before the first page is shown, when the header has no name yet.
            .onAppear { if !model.title.isEmpty { UIProbe.saw("settings.title", item: model.title) } }
            // A new header for each page, so VoiceOver reads the new page's name as it reads a page of the app.
            .id(model.title)
            .murmeliLook()
    }
}

/// One settings page: the pane from under the page's title, as wide as the page up to 900 pt (#232, D-121).
struct SettingsPage<Content: View>: View {
    /// The page's own height, each time it changes: a page that grows by itself (Languages when you add one), or whose
    /// text wraps differently in a narrower window, gets its whole scroll area.
    var onHeight: (CGFloat) -> Void = { _ in }
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: DesignScale.settingsWidth, alignment: .leading)
            .uiProbeFrame("settings.column", item: "column")
            .padding(.horizontal, DesignScale.pageMargin)
            .padding(.bottom, DesignScale.xxl)
            // Its own height at this width, whatever the scroll area offers: offered too little, a text would be cut
            // and the page would report the height it had before the window got narrower.
            .fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { proxy in
                Color.clear
                    .onAppear { onHeight(proxy.size.height) }
                    .onChange(of: proxy.size.height) { _, height in onHeight(height) }
            })
            // A page shorter than the window sits at its top, a wide window's extra space on the right; the height reported
            // above stays the page's own.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // Where the UI checks find a row on the page, the same at every scroll position.
            .coordinateSpace(name: SettingsPageSpace.name)
    }
}

/// The pages' own heights as SwiftUI reports them, passed on to the container.
@MainActor
final class PageHeights {
    private(set) var values: [Int: CGFloat] = [:]
    var onChange: (Int) -> Void = { _ in }

    func report(_ index: Int, _ height: CGFloat) {
        let height = height.rounded(.up)
        guard values[index] != height else { return }
        values[index] = height
        onChange(index)
    }
}

/// Holds the pages, shows one at a time from its top, and keeps the window inside its screen (D-50).
@MainActor
final class PageContainer: NSViewController, NSWindowDelegate {
    private let pages: [NSViewController]
    private let heights: PageHeights
    /// Each page sits in its own scroll view, made when the page is first shown.
    private var scrollers: [PaneScrollView?]
    private var currentIndex: Int?
    private let titles: [String]
    private let headerModel = SettingsHeaderModel()
    /// What was removed from a list on the shown page, and the way back (#216, D-114).
    private let undo: UndoMessages
    private lazy var message = UndoMessageHost(messages: undo)
    private lazy var header: NSView = {
        let view = NSHostingView(rootView: SettingsPageHeader(model: headerModel))
        // It starts at the window's top, under the clear title bar.
        view.safeAreaRegions = []
        view.sizingOptions = []
        return view
    }()
    private let scrollObserver = ScrollObserver()

    init(heights: PageHeights, pages: [NSViewController], titles: [String], undo: UndoMessages) {
        self.undo = undo
        self.pages = pages
        self.titles = titles
        self.heights = heights
        self.scrollers = Array(repeating: nil, count: pages.count)
        super.init(nibName: nil, bundle: nil)
        pages.forEach(addChild)
        heights.onChange = { [weak self] index in
            guard let self, index == self.currentIndex else { return }
            self.layoutPage()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func loadView() {
        view = TopDownView(frame: NSRect(x: 0, y: 0, width: SettingsPageWidth.smallest, height: 400))
        view.addSubview(header)
        view.addSubview(message)
        scrollObserver.changed = { [weak self] in self?.headerModel.scrolled = $0 }
    }

    var shown: PaneScrollView? { currentIndex.map(scroller) }
    var neededHeight: CGFloat { currentIndex.map { Self.height(of: pages[$0], width: scroller($0).frame.width) } ?? 0 }

    override func viewDidAppear() {
        super.viewDidAppear()
        layoutPage()
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        undo.clear()
    }

    func show(_ index: Int) {
        guard index != currentIndex else { return }
        undo.clear()
        // A field still being edited in the page you leave keeps its value and gives up the keyboard; the sidebar keeps it, so
        // the arrow keys go on through the pages.
        if let current = currentIndex, let focused = view.window?.firstResponder as? NSView, focused.isDescendant(of: scroller(current)) {
            view.window?.makeFirstResponder(nil)
        }
        currentIndex.map(scroller)?.removeFromSuperview()
        currentIndex = index
        let incoming = scroller(index)
        view.addSubview(incoming, positioned: .below, relativeTo: header)
        headerModel.title = titles[index]
        layoutPage()
        incoming.scrollToTop()
        headerModel.scrolled = false
        scrollObserver.watch(incoming)
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        layoutPage()
    }


    /// The header at the top, the page below it, as wide as the content and as tall as the window leaves; the page itself
    /// as tall as it needs, at least as tall as what is shown.
    private func layoutPage() {
        guard let index = currentIndex else { return }
        let scroller = scroller(index)
        let top = SettingsPageHeader.height
        let headerFrame = NSRect(x: 0, y: 0, width: view.bounds.width, height: top)
        if header.frame != headerFrame { header.frame = headerFrame }
        let frame = NSRect(x: 0, y: top, width: view.bounds.width, height: max(0, view.bounds.height - top))
        if scroller.frame != frame { scroller.frame = frame }
        let messageFrame = NSRect(x: 0, y: view.bounds.height - UndoMessageHost.height, width: view.bounds.width, height: UndoMessageHost.height)
        if message.frame != messageFrame { message.frame = messageFrame }
        let needed = heights.values[index] ?? Self.height(of: pages[index], width: frame.width)
        let size = NSSize(width: frame.width, height: max(needed, frame.height))
        if scroller.documentView?.frame.size != size { scroller.documentView?.frame.size = size }
    }

    /// The page's scroll view, made the first time the page is shown.
    private func scroller(_ index: Int) -> PaneScrollView {
        if let scroller = scrollers[index] { return scroller }
        let scroller = PaneScrollView(pane: pages[index].view)
        scrollers[index] = scroller
        return scroller
    }

    /// Keeps the window inside the screen it is on, no taller than the screen allows (D-50).
    func fitToScreen() {
        guard let window = view.window else { return }
        let limit = SettingsWindowController.heightLimitForChecks ?? .greatestFiniteMagnitude
        var frame = window.frame
        var most = window.frameRect(forContentRect: NSRect(x: 0, y: 0, width: 1, height: limit)).height
        if let visible = WindowStage.visibleFrame(for: window) { most = min(most, visible.height) }
        if frame.height > most {
            frame.origin.y += frame.height - most
            frame.size.height = most
        }
        if let visible = WindowStage.visibleFrame(for: window) {
            if frame.minY < visible.minY { frame.origin.y = visible.minY }
            if frame.maxY > visible.maxY { frame.origin.y = visible.maxY - frame.height }
        }
        if frame != window.frame { window.setFrame(frame, display: true) }
        view.layoutSubtreeIfNeeded()
        layoutPage()
    }

    /// Moved to another display, perhaps a smaller one.
    func windowDidChangeScreen(_ notification: Notification) {
        fitToScreen()
    }

    /// The page's own height at this width, measured by SwiftUI (also for a page not shown yet); it is offered no height,
    /// or it would fill what it is offered.
    private static func height(of page: NSViewController, width: CGFloat) -> CGFloat {
        if let hosting = page as? NSHostingController<AnyView> {
            let size = hosting.sizeThatFits(in: NSSize(width: width, height: 1))
            if size.height >= 1 { return size.height.rounded(.up) }
        }
        return page.view.fittingSize.height
    }
}

/// Holds one page and scrolls it when the window is shorter (D-50). The page is pinned to the top, so it
/// starts at its top and stays there while the window changes height.
final class PaneScrollView: NSScrollView {
    /// The page.
    let pane: NSView

    init(pane: NSView) {
        self.pane = pane
        super.init(frame: .zero)
        let document = TopDownView(frame: pane.frame)
        pane.frame = document.bounds
        pane.autoresizingMask = [.width, .height]
        automaticallyAdjustsContentInsets = false
        document.addSubview(pane)
        documentView = document
        drawsBackground = false
        hasVerticalScroller = true
        autohidesScrollers = true
        borderType = .noBorder
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Whether the pane is taller than what is shown, so it scrolls.
    var scrolls: Bool { (documentView?.frame.height ?? 0) > frame.height + 0.5 }
    var isAtTop: Bool { contentView.bounds.minY < 0.5 }

    func scrollToTop() {
        contentView.scroll(to: .zero)
        reflectScrolledClipView(contentView)
    }

    /// Shows the page's last sections, for `demo check`.
    func scrollToEnd() {
        let most = max(0, (documentView?.frame.height ?? 0) - contentView.bounds.height)
        contentView.scroll(to: NSPoint(x: 0, y: most))
        reflectScrolledClipView(contentView)
    }
}

/// The main window, and the settings' own window in `demo check` (#181). On macOS 14 each settings page's grouped form is a scroll view of its own, as tall as its content, inside the
/// page's `PaneScrollView` (D-50); it can't scroll and keeps the mouse wheel and trackpad events it gets. So the
/// window decides where a scroll gesture goes when it starts: a list that can still scroll that way keeps it, as
/// usual; otherwise the page scrolls. The rest of the gesture, momentum included, goes the same way (#182, D-90).
final class PagedWindow: NSWindow {
    /// While a click goes to its view: a table chooses its row on the press or, on newer macOS versions, when the button is up.
    private var isInClick = false
    private var afterClick: [() -> Void] = []

    /// Runs at once, or when the click being handled is over: for a change that moves what the click is on.
    func afterClick(_ work: @escaping () -> Void) {
        if isInClick { afterClick.append(work) } else { work() }
    }

    /// Set by `demo check` around a click (`clickInFront`), never in the app.
    var actsInFront = false
    override var isKeyWindow: Bool { actsInFront || super.isKeyWindow }

    /// On `demo check`'s stage, AppKit must not pull the window back onto a display (#190, D-98).
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        WindowStage.area == nil ? super.constrainFrameRect(frameRect, to: screen) : frameRect
    }

    /// The settings page shown, nil while the window shows something else.
    var shownPage: () -> PaneScrollView? = { nil }
    /// Closed by you since it was last shown; a minimized window or a hidden app doesn't count.
    var isClosed = false

    override func close() {
        isClosed = true
        super.close()
    }
    /// Where the current gesture goes: the page, or nil for the usual way (a list under the pointer scrolls itself).
    private weak var gestureTarget: PaneScrollView?
    /// A gesture started but its direction isn't known yet (a trackpad's first events may not move).
    private var deciding = false

    override func sendEvent(_ event: NSEvent) {
        guard event.type == .scrollWheel else {
            LastInput.shared.saw(event)
            guard event.type == .leftMouseDown || event.type == .leftMouseUp else { return super.sendEvent(event) }
            isInClick = true
            super.sendEvent(event)
            isInClick = false
            let waiting = afterClick
            afterClick = []
            return waiting.forEach { $0() }
        }
        let starts = event.phase.contains(.began) || event.phase.contains(.mayBegin)
            || (event.phase.isEmpty && event.momentumPhase.isEmpty)
        if starts {
            gestureTarget = nil
            deciding = true
        }
        if deciding, event.scrollingDeltaY != 0 {
            gestureTarget = target(for: event)
            deciding = false
        }
        if let gestureTarget { gestureTarget.scrollWheel(with: event) } else { super.sendEvent(event) }
    }

    /// The page, unless a list on the page under the pointer can still scroll in the gesture's direction: that one
    /// gets the gesture the usual way.
    private func target(for event: NSEvent) -> PaneScrollView? {
        let point = event.locationInWindow
        guard let page = shownPage(), page.scrolls, let document = page.documentView,
              page.convert(page.bounds, to: nil).contains(point) else { return nil }
        if Self.scrollViews(in: document).contains(where: {
            !$0.isHiddenOrHasHiddenAncestor && $0.convert($0.bounds, to: nil).contains(point)
                && Self.canScroll($0, deltaY: event.scrollingDeltaY)
        }) { return nil }
        return page
    }

    /// Every scroll view inside a view, found by frame rather than by hit testing, which SwiftUI may answer with a
    /// view above the list.
    private static func scrollViews(in view: NSView) -> [NSScrollView] {
        view.subviews.flatMap { sub in ((sub as? NSScrollView).map { [$0] } ?? []) + scrollViews(in: sub) }
    }

    /// Whether a scroll view can move further that way: up for a positive delta, down for a negative one.
    private static func canScroll(_ scroller: NSScrollView, deltaY: CGFloat) -> Bool {
        guard let document = scroller.documentView else { return false }
        let visible = scroller.documentVisibleRect
        let height = document.frame.height
        guard height > visible.height + 0.5 else { return false }
        let atTop = document.isFlipped ? visible.minY < 0.5 : visible.maxY > height - 0.5
        let atBottom = document.isFlipped ? visible.maxY > height - 0.5 : visible.minY < 0.5
        return deltaY > 0 ? !atTop : !atBottom
    }
}

/// Counts from the top, so a pane placed at the origin stays at the top while the window changes height.
private final class TopDownView: NSView {
    override var isFlipped: Bool { true }
}

/// A settings page in the main window's detail (#181, D-93): the pages of `SettingsWindowController`, at the pane chosen
/// in the sidebar.
struct SettingsDetail: NSViewControllerRepresentable {
    let controller: SettingsWindowController
    let pane: SettingsWindowController.Pane

    func makeNSViewController(context: Context) -> NSViewController {
        let pages = controller.pagesController
        // Shown elsewhere before (another section came in between): taken back from there.
        pages.view.removeFromSuperview()
        pages.removeFromParent()
        controller.showPage(pane)
        return pages
    }

    func updateNSViewController(_ pages: NSViewController, context: Context) {
        controller.showPage(pane)
    }
}
