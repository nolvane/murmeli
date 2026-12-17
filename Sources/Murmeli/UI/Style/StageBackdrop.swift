import SwiftUI

/// The stand-in desktop behind a picture of the pill: the design system's setup backdrop (`setup-backdrop-top` #8C9EBF to
/// `setup-backdrop-bottom` #D1C7DB, the same in light and dark), so the glass reads. The setup assistant's "How to dictate"
/// and the rendered previews share it (#239, D-127); it is the assistant's only gradient.
enum StageBackdrop {
    static let gradient = LinearGradient(colors: [Color(hex: 0x8C9EBF), Color(hex: 0xD1C7DB)],
                                         startPoint: .top, endPoint: .bottom)
}
