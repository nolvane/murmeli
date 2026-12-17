import CoreGraphics
import MurmeliKit
import Testing

@Suite("Design scale (#157, D-70; #213, D-108)")
struct DesignScaleTests {
    @Test("The spacing scale, the page insets, the corners and the title sizes are the design system's")
    func values() {
        #expect(DesignScale.spacings == [4, 8, 12, 16, 24, 32])
        #expect([DesignScale.xs, DesignScale.s, DesignScale.m, DesignScale.l, DesignScale.xl, DesignScale.xxl]
                == DesignScale.spacings)
        #expect(DesignScale.settingsWidth == 900 && DesignScale.pageMargin == 32)
        #expect(DesignScale.controlRadius == 8 && DesignScale.innerRadius == 6 && DesignScale.groupRadius == 12)
        #expect(DesignScale.controlHeight == 30)
        #expect([DesignScale.pageTitle, DesignScale.section, DesignScale.body, DesignScale.help, DesignScale.caption]
                == [24, 16, 14, 13, 12])
        #expect(DesignScale.figure == 30 && DesignScale.setupTitle == 30)  // figure 30 pt since #227 (D-126)
        #expect(DesignScale.headerTop == 28 && DesignScale.pageMargin == 32)
        #expect(DesignScale.sidebarWidth == 216 && DesignScale.sidebarTop == 52 && DesignScale.sidebarRow == 32)
    }

    @Test("Only values of the scale, and no space, count as on the scale")
    func onScale() {
        #expect(DesignScale.isOnScale(0))
        #expect(DesignScale.spacings.allSatisfy(DesignScale.isOnScale))
        #expect(!DesignScale.isOnScale(10))
        #expect(!DesignScale.isOnScale(14))
    }
}
