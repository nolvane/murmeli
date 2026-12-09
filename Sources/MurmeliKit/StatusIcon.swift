/// What the menu bar icon shows in each state (#40).
///
/// While the speech model is not ready, the icon keeps Murmeli's waveform and carries a small badge in its
/// bottom corner, so it stays recognisable and tells downloading from preparing (D-22).
public enum StatusIcon {
    public enum Phase: Hashable, Sendable {
        case recording, transcribing, downloading, preparing, ready, failed
    }

    public enum Badge: Equatable, Sendable {
        case download, preparing
        /// A red dot while recording: the icon itself stays the same (owner's decision, 2026-12-09, D-22).
        case recording

        /// A filled SF Symbol, drawn small into the badge circle. Three dots for preparing (owner's decision on #40).
        public var symbol: String {
            switch self {
            case .download: return "arrow.down.circle.fill"
            case .preparing: return "ellipsis.circle.fill"
            case .recording: return "circle.fill"
            }
        }
    }

    public struct Look: Equatable, Sendable {
        public let symbol: String
        public let badge: Badge?
        /// The red recording dot: the waveform is then drawn in the menu bar's text color, since an image with a red
        /// part can't be a template image; every other state is a template image the menu bar tints.
        public let tintRed: Bool

        public init(symbol: String, badge: Badge?, tintRed: Bool) {
            self.symbol = symbol
            self.badge = badge
            self.tintRed = tintRed
        }
    }

    public static func look(for phase: Phase) -> Look {
        switch phase {
        case .recording: return Look(symbol: "waveform", badge: .recording, tintRed: true)
        case .transcribing: return Look(symbol: "waveform.circle", badge: nil, tintRed: false)
        case .downloading: return Look(symbol: "waveform", badge: .download, tintRed: false)
        case .preparing: return Look(symbol: "waveform", badge: .preparing, tintRed: false)
        case .ready: return Look(symbol: "waveform", badge: nil, tintRed: false)
        case .failed: return Look(symbol: "exclamationmark.triangle", badge: nil, tintRed: false)
        }
    }
}
