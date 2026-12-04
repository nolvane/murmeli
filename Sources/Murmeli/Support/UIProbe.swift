import SwiftUI

/// What a few views report while `demo check` runs: which state they actually showed (#44). SwiftUI only
/// builds its accessibility tree for an assistive client, so the check can't read the window that way.
/// Off unless the check turns it on; then a view marks itself when it appears.
@MainActor
enum UIProbe {
    static var isRecording = false
    private(set) static var seen: [String: Int] = [:]

    static func reset() { seen = [:] }

    static func saw(_ mark: String) {
        guard isRecording else { return }
        seen[mark, default: 0] += 1
    }

    static func count(_ mark: String) -> Int { seen[mark] ?? 0 }
}

extension View {
    /// Marks this view for `demo check` when it appears; does nothing in normal use.
    func uiProbe(_ mark: String) -> some View {
        onAppear { UIProbe.saw(mark) }
    }
}
