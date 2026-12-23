import AppKit
import SwiftUI
import MurmeliKit

/// A borderless panel that floats above everything and never takes focus, so the text still lands in the app you were
/// typing in. Clicks go through it, except on the pill itself (#230, D-124): there a click stops a recording, a drag moves
/// the pill and snaps it to the nearest of four places (#263, D-136), and any other click is taken and dropped until the
/// pill is gone, so none reaches the app below.
@MainActor
final class OverlayController {
    let model = OverlayModel()

    init() {
        // On the next turn, so the meeting bar has moved first and the pill at the top goes below it (#284, D-150).
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.displaysChanged() } }
        }
    }

    deinit { screenObserver.map(NotificationCenter.default.removeObserver) }

    private nonisolated(unsafe) var screenObserver: NSObjectProtocol?

    private(set) var panel: PillPanel?
    private var hideTask: Task<Void, Never>?
    /// Tall enough for the upright pill at the left and right and its glow (#273, D-140).
    static let panelSize = NSSize(width: 640, height: 240)
    private var panelSize: NSSize { Self.panelSize }
    /// Reads the pointer while the panel is on screen; the pill's shape takes the mouse only while the pointer is on it.
    private var tracking: Timer?
    /// Where the pointer is; `demo check` puts in its own.
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }
    /// Whether the left button is down; `demo check` puts in its own. A hold whose release never reached the panel ends
    /// when the button is up (#263).
    var leftButtonDown: () -> Bool = { NSEvent.pressedMouseButtons & 1 != 0 }
    /// After a click stopped the recording, its pill keeps taking clicks for a double click's time, also once it is gone.
    private var clickedPill: (frame: NSRect, until: Date)?
    /// Where the pill shows (#263, D-136), from the setting; `onPlaceChosen` stores a place chosen by a drag.
    var place: PillPlace = .bottom {
        didSet {
            guard place != oldValue else { return }
            // The pill slides to its new edge inside the panel while the panel moves (#263).
            withAnimation(model.reduceMotion ? nil : .easeOut(duration: 0.25)) { model.place = place }
            // A place chosen in Settings while the pill shows moves it there at once.
            if !placingByDrop, let panel, panel.isVisible, !held {
                let center = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
                snap(panel, to: origin(for: place, in: WindowStage.area ?? Self.visibleFrame(nearest: center)))
            }
        }
    }
    private var placingByDrop = false
    var onPlaceChosen: (PillPlace) -> Void = { _ in }
    /// The meeting bar's frame while it shows, so the pill at the top goes below it (#263, AC10).
    var meetingBar: () -> NSRect? = { nil }
    /// The pill is held by the mouse: it doesn't hide under the pointer, and a hide waits for the release.
    private var held = false {
        didSet { buttonUpSince = nil }
    }
    /// The button is up, but its release hasn't reached the panel. On a busy Mac a quick click arrives late, and its release
    /// is still on the way: the hold ends only after `lostRelease` seconds without it (D-156).
    private var buttonUpSince: Date?
    static let lostRelease = 0.5
    private var hideWhenReleased = false
    private var snapping: Timer?

    func showListening(note: Bool = false) {
        model.meter.reset()
        model.previewText = ""
        model.isNote = note
        show(.listening)
    }

    func pushLevel(_ level: Float) {
        model.meter.push(level)
    }

    func setPreview(_ text: String) {
        guard model.phase == .listening || model.phase == .transcribing else { return }
        model.previewText = text
    }

    func showTranscribing() {
        // What the notice said about the recording is over with it.
        endNotice()
        show(.transcribing)
    }

    /// The text is being rewritten (#38) or translated (#65): the indigo light with its sparkle and the glow, no style
    /// or language name (#161), and the cleaned text above it when live preview is on (empty otherwise).
    func showRewriting(text: String) {
        model.previewText = text
        show(.rewriting)
    }

    func showDone(hideAfter delay: TimeInterval = 0.9) {
        model.previewText = ""
        show(.done, hideAfter: delay)
    }

    /// `onClick`: a click on the pill, or VoiceOver's press, does this instead of nothing (#289, D-151).
    func showMessage(_ text: String, symbol: String = "info.circle", duration: TimeInterval = 2.6, onClick: (() -> Void)? = nil) {
        model.previewText = ""
        show(.message(text, symbol: symbol), hideAfter: Self.readingTime(text, atLeast: duration))
        model.onMessageClick = onClick
        announce(text)
    }

    /// The widest a message's line gets in the pill at the bottom and top; a longer one takes two lines (#284, D-150).
    static let messageWidth: CGFloat = 380
    static let messageFont = NSFont.systemFont(ofSize: 13, weight: .medium)

    /// A message on two lines stays about 4 s, so it can be read.
    static func readingTime(_ text: String, atLeast duration: TimeInterval) -> TimeInterval {
        (text as NSString).size(withAttributes: [.font: messageFont]).width > messageWidth ? max(duration, 4) : duration
    }

    /// VoiceOver reads the pill's messages, also while another app is in front (#290, D-152); `demo check` counts them.
    var announce: (String) -> Void = { text in
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// A line in the bubble beside the pill, which keeps its wave and its stop click (#289, D-151): for `seconds`, or until
    /// the text is written. Not read out while the microphone listens, which would record it.
    func showNotice(_ text: String, seconds: TimeInterval? = nil) {
        noticeTask?.cancel()
        model.notice = text
        noticeTask = seconds.map { after($0) { [weak self] in self?.model.notice = nil } }
    }

    private var noticeTask: Task<Void, Never>?

    /// The state a short message covers, shown again after it (#283, D-149).
    private var covered: (phase: OverlayModel.Phase, preview: String, notice: String?)?

    /// A message over a dictation that is still being written: after it the pill shows that work again.
    func showBriefly(_ text: String, symbol: String, duration: TimeInterval = 1.6) {
        let below = covered ?? (model.phase, model.previewText, model.notice)
        guard below.phase == .transcribing || below.phase.isRewriting else { return showMessage(text, symbol: symbol, duration: duration) }
        model.previewText = ""
        show(.message(text, symbol: symbol))
        announce(text)
        covered = below
        hideTask = after(Self.readingTime(text, atLeast: duration)) { [weak self] in
            guard let self, let below = self.covered else { return }
            self.model.previewText = below.preview
            self.show(below.phase)
            self.model.notice = below.notice
        }
    }

    /// The paste ended without anything to say: a pill that still shows the work goes away (#283, D-149).
    func hideWork() {
        guard covered != nil || model.phase == .transcribing || model.phase.isRewriting else { return }
        hide()
    }

    /// Reading the selection aloud (#132): a speaker and "Esc to stop" until the reading ends.
    func showReading() {
        model.previewText = ""
        show(Self.readingPhase)
    }

    /// Whether the pill still shows the reading, not a message that replaced it meanwhile.
    var showsReading: Bool { model.phase == Self.readingPhase }

    private static var readingPhase: OverlayModel.Phase {
        .message(String(localized: "Reading aloud · Esc to stop"), symbol: "speaker.wave.2")
    }

    func hide() {
        hideTask?.cancel()
        covered = nil
        if held {
            hideWhenReleased = true
            return
        }
        model.phase = .hidden
        model.previewText = ""
        model.onMessageClick = nil
        endNotice()
        // Let the collapse animation come to rest before the panel goes away (#56), and a double click's second click
        // land on the panel (#230).
        let clickRoom = clickedPill.map { $0.until.timeIntervalSinceNow } ?? 0
        hideTask = after(max(OverlayMotion.collapseDuration, clickRoom)) { [weak self] in
            guard let self, self.model.phase == .hidden else { return }
            self.endHold()
            self.panel?.orderOut(nil)
            self.stopTracking()
        }
    }

    private func after(_ seconds: TimeInterval, _ action: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            action()
        }
    }

    // MARK: - Clicks on the pill (#230)

    /// The pill's shape on the screen, or nil while none shows.
    var pillOnScreen: NSRect? {
        guard let panel, panel.isVisible, model.phase != .hidden, model.pillFrame.width > 0 else { return nil }
        // SwiftUI's frame counts from the top of the panel.
        let frame = model.pillFrame
        return NSRect(x: panel.frame.minX + frame.minX, y: panel.frame.maxY - frame.maxY, width: frame.width, height: frame.height)
    }

    /// Whether a point on the screen is on the pill: its capsule, not the corners beside the round ends.
    func pillContains(_ point: NSPoint) -> Bool {
        if let clickedPill, clickedPill.until > Date(), clickedPill.frame.contains(point) { return true }
        guard let pill = pillOnScreen else { return false }
        // Upright at the side, the rounded ends are at the top and bottom (#273).
        let radius = min(pill.width, pill.height) / 2
        return NSBezierPath(roundedRect: pill, xRadius: radius, yRadius: radius).contains(point)
    }

    /// The pointer moved: the panel takes the mouse only on the pill, and the listening pill shows its stop square.
    func pointerMoved(to point: NSPoint) {
        guard let panel else { return }
        if held {
            // The release went elsewhere (a system gesture, a lock, the panel ordered out): the hold ends here.
            guard !leftButtonDown() else {
                buttonUpSince = nil
                return
            }
            let since = buttonUpSince ?? Date()
            buttonUpSince = since
            guard Date().timeIntervalSince(since) >= Self.lostRelease else { return }
            endHold()
            released()
        }
        let onPill = panel.isVisible && pillContains(point)
        if panel.ignoresMouseEvents == onPill { panel.ignoresMouseEvents = !onPill }
        let hover = onPill && model.phase == .listening
        if model.pointerOver != hover { model.pointerOver = hover }
    }

    // MARK: - Dragging the pill (#263, D-136)

    /// The mouse went down: on a showing pill's shape it is held until the release; anywhere else (the pointer just left
    /// it, or a pill already gone) the press is dropped and can't drag.
    private func pressed(at point: NSPoint) -> Bool {
        guard model.phase != .hidden, pillOnScreen != nil, pillContains(point) else { return false }
        held = true
        return true
    }

    /// Ends a hold without a release: the panel forgets its press.
    private func endHold() {
        held = false
        panel?.cancelPress()
    }

    /// The pill was dragged and let go: it snaps to the nearest place of the display under the pointer, or the nearest
    /// display, and that place is stored.
    private func dropped(at point: NSPoint) {
        held = false
        guard let panel else { return }
        let area = WindowStage.area ?? Self.visibleFrame(nearest: point)
        let chosen = PillPlace.nearest(to: point, in: area)
        placingByDrop = true
        place = chosen
        placingByDrop = false
        onPlaceChosen(chosen)
        let target = origin(for: chosen, in: area)
        snap(panel, to: target)
        released()
    }

    /// Moves the panel to its place: at once with Reduce Motion, else eased over a quarter second, a step per frame on the
    /// main run loop so nothing holds it (D-31).
    private func snap(_ panel: NSPanel, to target: NSPoint) {
        snapping?.invalidate()
        snapping = nil
        let start = panel.frame.origin
        guard !model.reduceMotion, start != target else {
            panel.setFrameOrigin(target)
            return
        }
        let began = Date(), duration = 0.25
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self, weak panel] timer in
            MainActor.assumeIsolated {
                guard let panel else { return timer.invalidate() }
                let t = min(1, Date().timeIntervalSince(began) / duration)
                let eased = 1 - pow(1 - t, 3)
                panel.setFrameOrigin(NSPoint(x: start.x + (target.x - start.x) * eased, y: start.y + (target.y - start.y) * eased))
                if t >= 1 {
                    timer.invalidate()
                    self?.snapping = nil
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        snapping = timer
    }

    /// The release, after a drag or a click: a hide that waited goes ahead.
    private func released() {
        held = false
        if hideWhenReleased {
            hideWhenReleased = false
            hide()
        }
    }

    /// The visible frame of the display under a point, else of the nearest display.
    static func visibleFrame(nearest point: NSPoint) -> NSRect {
        let screens = NSScreen.screens
        if let under = screens.first(where: { NSMouseInRect(point, $0.frame, false) }) { return under.visibleFrame }
        func distance(_ frame: NSRect) -> CGFloat {
            let dx = max(frame.minX - point.x, 0, point.x - frame.maxX), dy = max(frame.minY - point.y, 0, point.y - frame.maxY)
            return dx * dx + dy * dy
        }
        return screens.min { distance($0.frame) < distance($1.frame) }?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero
    }

    /// The panel's origin for a place; at the top, below the meeting bar where it would cover it (#263, AC10).
    private func origin(for place: PillPlace, in area: NSRect) -> NSPoint {
        var origin = place.panelOrigin(panel: panelSize, in: area)
        if place == .top, let bar = meetingBar(), bar.intersects(NSRect(origin: origin, size: panelSize)) {
            origin.y = min(origin.y, bar.minY - panelSize.height)
        }
        return origin
    }

    private func endNotice() {
        noticeTask?.cancel()
        noticeTask = nil
        model.notice = nil
    }

    /// The displays or the Dock changed (#284, D-150): a pill that shows moves to its place on the display it is on, or on the
    /// nearest one when that is gone. A held pill goes to its place at the release.
    func displaysChanged() {
        guard let panel, panel.isVisible, !held else { return }
        let center = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        snap(panel, to: origin(for: place, in: WindowStage.area ?? Self.visibleFrame(nearest: center)))
    }

    /// A click on the pill: stops a recording while listening, does what a message offers, and nothing else.
    private func clicked(at point: NSPoint) {
        guard let pill = pillOnScreen, pillContains(point) else { return }
        if case .message = model.phase, let action = model.onMessageClick {
            clickedPill = (pill, Date().addingTimeInterval(NSEvent.doubleClickInterval))
            model.onMessageClick = nil
            return action()
        }
        guard model.phase == .listening else { return }
        clickedPill = (pill, Date().addingTimeInterval(NSEvent.doubleClickInterval))
        model.pointerOver = false
        model.onStop?()
    }

    private func startTracking() {
        guard tracking == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pointerMoved(to: self.pointer())
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        tracking = timer
    }

    private func stopTracking() {
        tracking?.invalidate()
        tracking = nil
        panel?.ignoresMouseEvents = true
        model.pointerOver = false
    }

    // MARK: - Panel

    private func show(_ phase: OverlayModel.Phase, hideAfter delay: TimeInterval? = nil) {
        hideTask?.cancel()
        covered = nil
        let panel = self.panel ?? makePanel()
        self.panel = panel
        // A new recording shows on the pointer's display, also while a message or a clicked pill still shows; a later state
        // stays where its recording was.
        if !panel.isVisible || phase == .listening {
            snapping?.invalidate()
            snapping = nil
            position(panel)
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
        if phase == .listening { clickedPill = nil }
        model.onMessageClick = nil
        // The notice stays while the text is written and goes with the result.
        if phase != .transcribing, !phase.isRewriting { endNotice() }
        model.phase = phase
        startTracking()

        if let delay {
            hideTask = after(delay) { [weak self] in self?.hide() }
        }
    }

    private func makePanel() -> PillPanel {
        let panel = PillPanel(
            contentRect: NSRect(origin: .zero, size: panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.onClick = { [weak self] point in
            self?.clicked(at: point)
            self?.released()
        }
        panel.onPress = { [weak self] point in self?.pressed(at: point) ?? false }
        panel.onDrop = { [weak self] point in self?.dropped(at: point) }
        let host = NSHostingView(rootView: OverlayView(model: model))
        host.frame = NSRect(origin: .zero, size: panelSize)
        panel.contentView = host
        return panel
    }

    /// The chosen place on the screen the pointer is on, inside its visible area (beside the Dock, below the menu bar);
    /// on the check's stage while one is set.
    private func position(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let frame = WindowStage.area ?? screen?.visibleFrame else { return }
        panel.setFrame(NSRect(origin: origin(for: place, in: frame), size: panelSize), display: false)
    }
}

/// The pill's panel (#230): never key, never main, so Murmeli never comes to the front. It takes the mouse only while the
/// pointer is on the pill; every mouse event it gets is handled here and goes no further.
final class PillPanel: NSPanel {
    /// A left click without a drag, in screen coordinates: told at the release, as a macOS button acts (#263, D-136).
    var onClick: (NSPoint) -> Void = { _ in }
    /// The mouse went down; false when it isn't on a showing pill, and the press is dropped.
    var onPress: (NSPoint) -> Bool = { _ in false }
    /// A drag ended at this point: the pill snaps to a place.
    var onDrop: (NSPoint) -> Void = { _ in }
    /// Moves under this many points still count as a click.
    static let dragThreshold: CGFloat = 4

    private var press: (point: NSPoint, origin: NSPoint)?
    private var dragging = false

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Forgets a press whose release will not come.
    func cancelPress() {
        press = nil
        dragging = false
    }

    override func sendEvent(_ event: NSEvent) {
        let point = convertPoint(toScreen: event.locationInWindow)
        switch event.type {
        case .leftMouseDown:
            dragging = false
            press = onPress(point) ? (point, frame.origin) : nil
        case .leftMouseDragged:
            // The panel moves itself: no window drag, which could make Murmeli active (D-124).
            guard let press else { break }
            let dx = point.x - press.point.x, dy = point.y - press.point.y
            if !dragging, (dx * dx + dy * dy).squareRoot() >= Self.dragThreshold { dragging = true }
            if dragging { setFrameOrigin(NSPoint(x: press.origin.x + dx, y: press.origin.y + dy)) }
        case .leftMouseUp:
            guard let start = press else { break }
            press = nil
            if dragging {
                dragging = false
                onDrop(point)
            } else {
                onClick(start.point)
            }
        case .rightMouseDown, .rightMouseUp, .rightMouseDragged, .otherMouseDown, .otherMouseUp, .otherMouseDragged,
             .scrollWheel:
            break
        default:
            super.sendEvent(event)
        }
    }
}
