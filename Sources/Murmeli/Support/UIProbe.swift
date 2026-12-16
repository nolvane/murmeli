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
    /// Per mark and item, the view's frame in its window's content, top-left origin.
    private(set) static var frames: [String: [String: CGRect]] = [:]

    /// Forgets what appeared, keeps where things are.
    static func clearSeen() { seen = [:] }

    static func reset() {
        seen = [:]
        widths = [:]
        frames = [:]
        // Values stay: a view reports one only when it changes, so the last one is still what it shows.
    }

    static func placed(_ mark: String, item: String, frame: CGRect) {
        guard isRecording else { return }
        frames[mark, default: [:]][item] = frame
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

    /// The last value a view reported for a mark, for state that changes while the view stays (#184).
    private(set) static var values: [String: String] = [:]

    static func reported(_ mark: String, value: String) {
        guard isRecording else { return }
        values[mark] = value
    }
}

extension View {
    /// Marks this view for `demo check` when it appears; does nothing in normal use.
    func uiProbe(_ mark: String, item: String = "") -> some View {
        onAppear { UIProbe.saw(mark, item: item) }
    }

    /// Reports a value each time it changes, to `demo check`; does nothing in normal use.
    @ViewBuilder
    func uiProbeValue(_ mark: String, value: String) -> some View {
        if UIProbe.isRecording {
            onAppear { UIProbe.reported(mark, value: value) }
                .onChange(of: value) { _, value in UIProbe.reported(mark, value: value) }
        } else {
            self
        }
    }

    /// Reports this view's laid-out width to `demo check`; does nothing in normal use.
    @ViewBuilder
    func uiProbeWidth(_ mark: String, item: String) -> some View {
        if UIProbe.isRecording { probedWidth(mark, item: item) } else { self }
    }

    /// Reports this view's frame in the window to `demo check`, so it can click it; nothing in normal use.
    @ViewBuilder
    func uiProbeFrame(_ mark: String, item: String, in space: CoordinateSpace = .global) -> some View {
        if UIProbe.isRecording {
            background(GeometryReader { geometry in
                Color.clear
                    .onAppear { UIProbe.placed(mark, item: item, frame: geometry.frame(in: space)) }
                    .onChange(of: geometry.frame(in: space)) { _, frame in UIProbe.placed(mark, item: item, frame: frame) }
            })
        } else {
            self
        }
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

/// Tells `demo check` whether the control it sits behind is enabled, as SwiftUI's environment has it (#233).
struct EnabledProbe: View {
    let mark: String
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Color.clear
            .onAppear { UIProbe.saw(mark, item: isEnabled ? "on" : "off") }
            .onChange(of: isEnabled) { _, enabled in UIProbe.saw(mark, item: enabled ? "on" : "off") }
    }
}
