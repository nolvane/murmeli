import MurmeliKit
import SwiftUI

/// The small "Beta" tag for what is still being tried out (D-49): after a setting's title, and on the meetings feature in
/// the sidebar and the reminder card (#267, D-134). `onGlass` for the meeting cards' glass, in system colors (design 6.2).
struct BetaTag: View {
    var onGlass = false
    /// On a chosen sidebar row the text is primary: secondary on the fill over the light accent stays below 4.5:1.
    var onChosen = false

    var body: some View {
        Text("Beta")
            .font(.look(.caption))
            .foregroundStyle(onGlass ? AnyShapeStyle(.secondary) : AnyShapeStyle(.look(onChosen ? .textPrimary : .textSecondary)))
            // The scale's 4 pt, so German "Besprechungen" and its tag fit the sidebar's row (#267).
            .padding(.horizontal, DesignScale.xs)
            .padding(.vertical, 1)
            .background(onGlass ? AnyShapeStyle(Color.secondary.opacity(0.14)) : AnyShapeStyle(.look(.fillControl)), in: Capsule())
            .fixedSize()
    }
}
