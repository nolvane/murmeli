import MurmeliKit
import AppKit
import SwiftUI

/// What the floating overlay shows.
@MainActor
final class OverlayModel: ObservableObject {

    enum Phase: Equatable {
        case hidden
        case listening
        case transcribing
        /// Rewriting by app (#38) or translating (#65): no name in the pill (#161).
        case rewriting
        case done
        case message(String, symbol: String)
    }

    /// Listening for a voice note (#85): the pill shows a note symbol and "Note" instead of the microphone.
    @Published var isNote = false

    @Published var phase: Phase = .hidden {
        didSet {
            guard phase != oldValue else { return }
            previousPhase = oldValue
            phaseChanged = Date().timeIntervalSinceReferenceDate
        }
    }
    /// The phase before this one and when it changed, so the wave blends from one into the other (#56).
    private(set) var previousPhase: Phase = .hidden
    private(set) var phaseChanged: TimeInterval = 0
    @Published var previewText = ""

    /// Where on the display the pill shows (#263, D-136): its edge decides the layout and where the live text goes.
    @Published var place: PillPlace = .bottom

    /// The pointer is on the listening pill (#230): its microphone turns into a stop square.
    @Published var pointerOver = false
    /// Where the pill's capsule is in the panel, from its top left; a click there stops a recording (#230).
    var pillFrame: CGRect = .zero
    /// A click on the listening pill, or VoiceOver's press on it (#230).
    var onStop: (() -> Void)?

    /// Updated ~45 times a second from the microphone. Not published: the overlay
    /// redraws every frame anyway and reads it from there.
    let meter = LevelMeter()

    var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
}

/// Smoothed microphone level plus a short history that the waveform ripples outward from the centre.
@MainActor
final class LevelMeter {
    static let historyLength = 13

    private(set) var smoothed: CGFloat = 0
    private(set) var history = [CGFloat](repeating: 0, count: LevelMeter.historyLength)

    func push(_ level: Float) {
        let value = CGFloat(level)
        // Fast attack, slower release, so syllables pop and pauses settle.
        smoothed = value > smoothed ? smoothed + (value - smoothed) * 0.6 : smoothed * 0.86 + value * 0.14
        history.removeLast()
        history.insert(smoothed, at: 0)
    }

    func reset() {
        smoothed = 0
        history = [CGFloat](repeating: 0, count: Self.historyLength)
    }
}
