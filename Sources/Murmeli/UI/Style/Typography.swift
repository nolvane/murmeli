import AppKit
import MurmeliKit
import SwiftUI

/// The windows' type styles (#213, D-108, `docs/design.md` 4.1.2), each in one size and weight of the system font.
enum LookText: CaseIterable {
    case setupTitle, pageTitle, section, rowLabel, body, help, caption, figure

    var size: CGFloat {
        switch self {
        case .setupTitle: return DesignScale.setupTitle
        case .pageTitle: return DesignScale.pageTitle
        case .section: return DesignScale.section
        case .rowLabel, .body: return DesignScale.body
        case .help: return DesignScale.help
        case .caption: return DesignScale.caption
        case .figure: return DesignScale.figure
        }
    }

    var weight: Font.Weight {
        switch self {
        case .setupTitle: return .bold
        case .pageTitle, .section, .figure: return .semibold
        case .rowLabel, .caption: return .medium
        case .body, .help: return .regular
        }
    }

    var nsWeight: NSFont.Weight {
        switch self {
        case .setupTitle: return .bold
        case .pageTitle, .section, .figure: return .semibold
        case .rowLabel, .caption: return .medium
        case .body, .help: return .regular
        }
    }
}

extension Font {
    static func look(_ style: LookText) -> Font { .system(size: style.size, weight: style.weight) }
}

extension NSFont {
    static func look(_ style: LookText) -> NSFont { .systemFont(ofSize: style.size, weight: style.nsWeight) }
}
