import MurmeliKit
import SwiftUI

/// The top of every page (#214, D-109, the design system's Page header): the page's name at the same place in the same size,
/// on its right the search and at most one main button, and where needed a second line. It stays while the page scrolls,
/// with a thin line under it once content is beneath; its empty parts move the window.
struct PageHeader<Trailing: View, SecondLine: View>: View {
    let title: String
    var scrolled = false
    /// Less than the page's margin where the header is over a narrow list.
    var trailingMargin = DesignScale.pageMargin
    @ViewBuilder let trailing: Trailing
    @ViewBuilder let secondLine: SecondLine

    init(_ title: String, scrolled: Bool = false, trailingMargin: CGFloat = DesignScale.pageMargin,
         @ViewBuilder trailing: () -> Trailing, @ViewBuilder secondLine: () -> SecondLine) {
        self.title = title
        self.scrolled = scrolled
        self.trailingMargin = trailingMargin
        self.trailing = trailing()
        self.secondLine = secondLine()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignScale.l) {
            HStack(spacing: DesignScale.m) {
                Text(verbatim: title)
                    .font(.look(.pageTitle))
                    .lineLimit(1)
                    .fixedSize()
                    .accessibilityAddTraits(.isHeader)
                    .uiProbeFrame("page.title", item: title)
                    .allowsHitTesting(false)
                Spacer(minLength: DesignScale.s)
                trailing
            }
            .frame(height: DesignScale.controlHeight)
            if SecondLine.self != EmptyView.self {
                HStack(spacing: DesignScale.m) { secondLine }
                    .frame(maxWidth: .infinity, minHeight: DesignScale.controlHeight, alignment: .leading)
            }
        }
        .padding(.leading, DesignScale.pageMargin)
        .padding(.trailing, trailingMargin)
        .padding(.top, DesignScale.headerTop)
        .padding(.bottom, DesignScale.l)
        .background(WindowDragArea())
        .background(.look(.surfaceContent))
        .overlay(alignment: .bottom) { if scrolled { RowDivider() } }
        .uiProbeFrame("page.header", item: title)
        .uiProbeValue("page.line", value: scrolled ? "shown" : "none")
    }
}

extension PageHeader where SecondLine == EmptyView {
    init(_ title: String, scrolled: Bool = false, @ViewBuilder trailing: () -> Trailing) {
        self.init(title, scrolled: scrolled, trailing: trailing) { EmptyView() }
    }
}

extension LookSearchField {
    /// In a page's header: 200 pt, and the first thing to get narrower in a small window.
    func inHeader() -> some View {
        frame(minWidth: 140, idealWidth: 200, maxWidth: 200)
            .uiProbeFrame("page.search", item: "field")
    }
}
