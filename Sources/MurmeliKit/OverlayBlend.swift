import Foundation

/// How the overlay's wave goes from one phase's bars to the next (#56, D-31): over `duration`, eased at both
/// ends, instead of switching in one frame when you let go of the shortcut or rewriting starts.
public enum OverlayBlend {

    /// Long enough to read as one movement, short enough not to lag behind the pill's own spring.
    public static let duration = 0.3

    /// The bar value `elapsed` seconds after the phase changed, between the old phase's and the new one's.
    public static func mix(from old: Double, to new: Double, elapsed: Double) -> Double {
        let progress = min(1, max(0, elapsed / duration))
        let eased = progress * progress * (3 - 2 * progress)
        if eased >= 1 { return new }
        return old + (new - old) * eased
    }
}
