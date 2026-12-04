import SwiftUI

/// What a few views report while `demo check` runs: which state they actually showed (#44). SwiftUI only
/// builds its accessibility tree for an assistive client, so the check can't read the window that way.
/// Off unless the check turns it on; then a view marks itself when it appears.
@MainActor
enum UIProbe {
    static var isRecording = false
    /// Per mark, the distinct items that showed it (a view can appear more than once after a new layout).
    private(set) static var seen: [String: Set<String>] = [:]
    private(set) static var widths: [String: [String: CGFloat]] = [:]

    static func reset() {
        seen = [:]
        widths = [:]
    }

    static func saw(_ mark: String, item: String) {
        guard isRecording else { return }
        seen[mark, default: []].insert(item)
    }

    static func measured(_ mark: String, item: String, width: CGFloat) {
        guard isRecording else { return }
        widths[mark, default: [:]][item] = width
    }

    static func count(_ mark: String) -> Int { seen[mark]?.count ?? 0 }
}

extension View {
    /// Marks this view for `demo check` when it appears; does nothing in normal use.
    func uiProbe(_ mark: String, item: String = "") -> some View {
        onAppear { UIProbe.saw(mark, item: item) }
    }

    /// Reports this view's laid-out width to `demo check`; does nothing in normal use.
    @ViewBuilder
    func uiProbeWidth(_ mark: String, item: String) -> some View {
        if UIProbe.isRecording { probedWidth(mark, item: item) } else { self }
    }

    private func probedWidth(_ mark: String, item: String) -> some View {
        background(GeometryReader { geometry in
            Color.clear
                .onAppear { UIProbe.measured(mark, item: item, width: geometry.size.width) }
                // The last layout wins: a first measurement may come from an unlimited width.
                .onChange(of: geometry.size.width) { _, width in UIProbe.measured(mark, item: item, width: width) }
        })
    }
}
