import MurmeliKit
import SwiftUI

/// What a page or a list shows when nothing is in it (#214, D-110, the design system's Empty state): a symbol, a title, one
/// line with the next step and at most one button, which is then the page's main one.
struct EmptyPage<Symbol: View, Action: View>: View {
    let title: LocalizedStringKey
    let text: LocalizedStringKey?
    let symbol: Symbol
    let action: Action

    init(_ title: LocalizedStringKey, text: LocalizedStringKey? = nil, @ViewBuilder symbol: () -> Symbol,
         @ViewBuilder action: () -> Action = { EmptyView() }) {
        self.title = title
        self.text = text
        self.symbol = symbol()
        self.action = action()
    }

    var body: some View {
        VStack(spacing: 0) {
            symbol
                .foregroundStyle(.look(.textSecondary))
                .accessibilityHidden(true)
                .padding(.bottom, DesignScale.m)
            Text(title)
                .font(.look(.section))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let text {
                Text(text)
                    .foregroundStyle(.look(.textSecondary))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, DesignScale.xs)
            }
            if Action.self != EmptyView.self {
                action
                    .buttonStyle(.look(.main))
                    .padding(.top, DesignScale.l)
            }
        }
        .frame(maxWidth: 360)
        .padding(DesignScale.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension EmptyPage where Symbol == EmptyPageSymbol {
    init(_ title: LocalizedStringKey, symbol: String, text: LocalizedStringKey? = nil,
         @ViewBuilder action: () -> Action = { EmptyView() }) {
        self.init(title, text: text, symbol: { EmptyPageSymbol(name: symbol) }, action: action)
    }
}

struct EmptyPageSymbol: View {
    let name: String
    var body: some View { Image(systemName: name).font(.system(size: 32)) }
}

/// A search without a match, on every page with a search.
struct NothingFound: View {
    var body: some View {
        EmptyPage("Nothing found", symbol: "magnifyingglass", text: "Check the spelling or search for another word.")
    }
}
