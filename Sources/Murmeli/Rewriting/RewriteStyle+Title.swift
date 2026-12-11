import MurmeliKit

extension RewriteStyle {
    /// The style's name in Settings and in the overlay.
    var title: String {
        switch self {
        case .formal: return String(localized: "Formal")
        case .informal: return String(localized: "Informal")
        case .short: return String(localized: "Short")
        case .precise: return String(localized: "Precise")
        case .developer: return String(localized: "Developer")
        }
    }
}
