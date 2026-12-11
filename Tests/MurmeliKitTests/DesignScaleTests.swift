import CoreGraphics
import MurmeliKit
import Testing

@Suite("Design scale (#157, D-70)")
struct DesignScaleTests {
    @Test("The spacing scale, the page insets, the corners and the title sizes are the design system's")
    func values() {
        #expect(DesignScale.spacings == [4, 8, 12, 16, 24, 36])
        #expect([DesignScale.xs, DesignScale.s, DesignScale.m, DesignScale.l, DesignScale.xl, DesignScale.xxl]
                == DesignScale.spacings)
        #expect(DesignScale.pageTop == 36 && DesignScale.pageSide == 48)
        #expect(DesignScale.controlRadius == 7 && DesignScale.groupRadius == 12)
        #expect(DesignScale.pageTitle == 22 && DesignScale.setupTitle == 30)
    }

    @Test("Only values of the scale, and no space, count as on the scale")
    func onScale() {
        #expect(DesignScale.isOnScale(0))
        #expect(DesignScale.spacings.allSatisfy(DesignScale.isOnScale))
        #expect(!DesignScale.isOnScale(10))
        #expect(!DesignScale.isOnScale(14))
    }
}
