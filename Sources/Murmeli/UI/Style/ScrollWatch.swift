import AppKit
import SwiftUI

/// Says whether a scroll view's content is beneath the page's header, which then shows a thin line (#214, D-109).
@MainActor
final class ScrollObserver {
    private var token: NSObjectProtocol?
    private weak var clip: NSClipView?
    private var last = false
    var changed: (Bool) -> Void = { _ in }

    func watch(_ scroll: NSScrollView) {
        guard scroll.contentView !== clip else { return }
        stop()
        clip = scroll.contentView
        scroll.contentView.postsBoundsChangedNotifications = true
        token = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.read() }
        }
        read()
    }

    func stop() {
        if let token { NotificationCenter.default.removeObserver(token) }
        token = nil
        clip = nil
    }

    private func read() {
        guard let clip else { return }
        let now = clip.bounds.minY > 0.5
        guard now != last else { return }
        last = now
        // After the layout that moved the content, which may be SwiftUI's own.
        DispatchQueue.main.async { [weak self] in self?.changed(now) }
    }
}

/// Behind the content of a SwiftUI `ScrollView`: finds its scroll view and watches it.
struct ScrollWatch: NSViewRepresentable {
    @Binding var scrolled: Bool

    func makeNSView(context: Context) -> NSView { Probe() }

    func updateNSView(_ view: NSView, context: Context) {
        (view as? Probe)?.observer.changed = { scrolled = $0 }
    }

    static func dismantleNSView(_ view: NSView, coordinator: ()) {
        (view as? Probe)?.observer.stop()
    }

    final class Probe: NSView {
        let observer = ScrollObserver()

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in
                guard let self, let scroll = self.enclosingScrollView else { return }
                self.observer.watch(scroll)
            }
        }
    }
}
