import MurmeliKit
import Testing

@Suite("A chosen row's ground (#214, D-109)")
struct RowGroundTests {
    @Test("Light when chosen, stronger for the arrow keys, also with the pointer on it (AC4, AC5)")
    func chosen() {
        for hovered in [false, true] {
            #expect(RowGround.color(selected: true, hovered: hovered, keyboard: false) == .accentSoft)
            #expect(RowGround.color(selected: true, hovered: hovered, keyboard: true) == .accentSoftStrong)
        }
    }

    @Test("Any other row only has one under the pointer, the keyboard changes nothing there")
    func others() {
        for keyboard in [false, true] {
            #expect(RowGround.color(selected: false, hovered: false, keyboard: keyboard) == nil)
            #expect(RowGround.color(selected: false, hovered: true, keyboard: keyboard) == .fillRow)
            #expect(RowGround.color(selected: false, hovered: true, keyboard: keyboard, hover: .fillControl) == .fillControl)
        }
    }
}
