/// What the menu bar icon shows in each state (#40, #156).
///
/// The icon is always the marmot (D-73, its head since D-94); a state shows as a small badge in its bottom corner, so the icon stays
/// recognisable and tells downloading, preparing, transcribing and a failed model apart (D-22).
public enum StatusIcon {
    public enum Phase: Hashable, Sendable {
        case recording, transcribing, downloading, preparing, ready, failed
    }

    public enum Badge: Equatable, Sendable, CaseIterable {
        case download, preparing
        /// A red dot while recording: the icon itself stays the same (owner's decision, 2026-12-09, D-22).
        case recording
        /// Transcribing: the waveform in a circle, as the icon was before the marmot (#156, D-73).
        case transcribing
        /// The model can't be used.
        case failed

        /// A filled SF Symbol, drawn small into the badge circle. Three dots for preparing (owner's decision on #40).
        public var symbol: String {
            switch self {
            case .download: return "arrow.down.circle.fill"
            case .preparing: return "ellipsis.circle.fill"
            case .recording: return "circle.fill"
            case .transcribing: return "waveform.circle.fill"
            case .failed: return "exclamationmark.circle.fill"
            }
        }
    }

    public struct Look: Equatable, Sendable {
        public let badge: Badge?
        /// The red recording dot: the marmot is then drawn in the menu bar's text color, since an image with a red
        /// part can't be a template image; every other state is a template image the menu bar tints.
        public let tintRed: Bool

        public init(badge: Badge?, tintRed: Bool) {
            self.badge = badge
            self.tintRed = tintRed
        }
    }

    public static func look(for phase: Phase) -> Look {
        switch phase {
        case .recording: return Look(badge: .recording, tintRed: true)
        case .transcribing: return Look(badge: .transcribing, tintRed: false)
        case .downloading: return Look(badge: .download, tintRed: false)
        case .preparing: return Look(badge: .preparing, tintRed: false)
        case .ready: return Look(badge: nil, tintRed: false)
        case .failed: return Look(badge: .failed, tintRed: false)
        }
    }
}
