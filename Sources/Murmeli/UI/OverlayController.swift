import AppKit
import SwiftUI
import MurmeliKit

/// A borderless panel that floats above everything, never takes focus and lets clicks through,
/// so the text still lands in the app you were typing in.
@MainActor
final class OverlayController {
    let model = OverlayModel()

    private(set) var panel: NSPanel?
    private var hideTask: Task<Void, Never>?
    private let panelSize = NSSize(width: 640, height: 180)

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
        show(.transcribing)
    }

    /// The text is being rewritten (#38): the style's name in the pill, and the cleaned text above it when
    /// live preview is on (empty otherwise).
    /// With a target (#65, D-52) the label names the language too: "Formal, English".
    func showRewriting(style: RewriteStyle, target: String? = nil, text: String) {
        model.previewText = text
        show(.rewriting(Self.rewritingLabel(style: style, target: target)))
    }

    static func rewritingLabel(style: RewriteStyle, target: String?) -> String {
        guard let target, let language = Locale.current.localizedString(forLanguageCode: target) else { return style.title }
        return "\(style.title), \(language)"
    }

    func showDone(hideAfter delay: TimeInterval = 0.9) {
        model.previewText = ""
        show(.done, hideAfter: delay)
    }

    func showMessage(_ text: String, symbol: String = "info.circle", duration: TimeInterval = 2.6) {
        model.previewText = ""
        show(.message(text, symbol: symbol), hideAfter: duration)
    }

    func hide() {
        hideTask?.cancel()
        model.phase = .hidden
        model.previewText = ""
        // Let the collapse animation come to rest before the panel goes away (#56).
        hideTask = after(OverlayMotion.collapseDuration) { [weak self] in
            guard let self, self.model.phase == .hidden else { return }
            self.panel?.orderOut(nil)
        }
    }

    private func after(_ seconds: TimeInterval, _ action: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            action()
        }
    }

    // MARK: - Panel

    private func show(_ phase: OverlayModel.Phase, hideAfter delay: TimeInterval? = nil) {
        hideTask?.cancel()
        let panel = self.panel ?? makePanel()
        self.panel = panel
        position(panel)
        if !panel.isVisible { panel.orderFrontRegardless() }
        model.phase = phase

        if let delay {
            hideTask = after(delay) { [weak self] in self?.hide() }
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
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
        let host = NSHostingView(rootView: OverlayView(model: model))
        host.frame = NSRect(origin: .zero, size: panelSize)
        panel.contentView = host
        return panel
    }

    /// Bottom centre of the screen the pointer is on, just above the Dock.
    private func position(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { return }
        let origin = NSPoint(x: frame.midX - panelSize.width / 2, y: frame.minY + 8)
        panel.setFrame(NSRect(origin: origin, size: panelSize), display: false)
    }
}
