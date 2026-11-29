import SwiftUI

/// A settings pane: a grouped form as tall as its content, so the window fits each pane.
struct SettingsPane<Content: View>: View {
    /// A pane with lists that scroll inside it keeps scrolling on: a pane that turns it off turns it
    /// off for every scroll view it contains (`scrollDisabled`).
    var innerScrolling = false
    @ViewBuilder let content: Content

    static var width: CGFloat { 540 }

    var body: some View {
        Form {
            content
        }
        .formStyle(.grouped)
        .scrollDisabled(!innerScrolling)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension Text {
    /// The small explanation under a settings section.
    func settingsFootnote() -> some View {
        font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A label with a second line of explanation.
struct DetailLabel: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.callout).foregroundStyle(.secondary)
        }
    }
}
