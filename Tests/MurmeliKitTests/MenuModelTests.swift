import CoreGraphics
import Testing
@testable import MurmeliKit

/// Murmeli's own menu (#228, D-128): its lines, layout, keyboard and placement.
struct MenuModelTests {
    typealias Entry = MenuModel.Entry

    static let edit = Entry.item(.init(title: "Edit", key: "↩"))
    static let copy = Entry.item(.init(title: "Copy", key: "⌘C"))
    static let off = Entry.item(.init(title: "Compare", isOff: true))
    static let delete = Entry.item(.init(title: "Delete", key: "⌫", isDestructive: true))

    @Test("Groups get one divider between them; empty groups leave none at an edge or doubled (AC1)")
    func entries() {
        let lines = MenuModel.entries([[], [Self.edit, Self.copy], [], [Self.delete], []])
        #expect(lines == [Self.edit, Self.copy, .divider, Self.delete])
        #expect(MenuModel.entries([[.title("Packs"), Self.edit]]) == [.title("Packs"), Self.edit])
        #expect(MenuModel.entries([[], []]).isEmpty)
    }

    @Test("Lines have fixed heights within a 6 pt inset; a height finds its line, the inset none")
    func layout() {
        let lines = MenuModel.entries([[.title("Packs"), Self.edit], [Self.delete]])
        let (tops, height) = MenuModel.tops(lines)
        #expect(tops == [6, 30, 60, 69])
        #expect(height == 105, "height \(height)")
        #expect(MenuModel.index(at: 3, in: lines) == nil)
        #expect(MenuModel.index(at: 30, in: lines) == 1)
        #expect(MenuModel.index(at: 59.9, in: lines) == 1)
        #expect(MenuModel.index(at: 60, in: lines) == 2)
        #expect(MenuModel.index(at: 98.9, in: lines) == 3)
        #expect(MenuModel.index(at: 100, in: lines) == nil)
    }

    @Test("The arrows skip dividers, titles and items that are off, and stop at the ends (AC6, AC9)")
    func arrows() {
        let lines = MenuModel.entries([[.title("Packs"), Self.edit, Self.off], [Self.delete]])
        // title, Edit, Compare (off), divider, Delete
        #expect(MenuModel.move(from: nil, forward: true, in: lines) == 1)
        #expect(MenuModel.move(from: 1, forward: true, in: lines) == 4)
        #expect(MenuModel.move(from: 4, forward: true, in: lines) == 4)
        #expect(MenuModel.move(from: 4, forward: false, in: lines) == 1)
        #expect(MenuModel.move(from: 1, forward: false, in: lines) == 1)
        #expect(MenuModel.move(from: nil, forward: false, in: lines) == 4)
        #expect(MenuModel.end(first: true, in: lines) == 1)
        #expect(MenuModel.end(first: false, in: lines) == 4)
        #expect(!MenuModel.isChoosable(lines, 2) && !MenuModel.isChoosable(lines, 0) && !MenuModel.isChoosable(lines, 3))
        #expect(MenuModel.move(from: nil, forward: true, in: [Self.off, .divider]) == nil)
    }

    @Test("Typing moves to the first item that starts with it, case and accents ignored, never to one that is off (AC6)")
    func typing() {
        let lines = [Entry.item(.init(title: "Éditer")), .item(.init(title: "Copier")), .item(.init(title: "Comparer", isOff: true)),
                     .item(.init(title: "Copier tout"))]
        #expect(MenuModel.match("e", from: nil, in: lines) == 0)
        #expect(MenuModel.match("co", from: nil, in: lines) == 1)
        #expect(MenuModel.match("copier t", from: nil, in: lines) == 3)
        #expect(MenuModel.match("com", from: 1, in: lines) == 1)
        #expect(MenuModel.match("x", from: 1, in: lines) == 1)
    }

    @Test("Under the anchor; above it near the bottom; moved left at the right edge; scrolling when taller than the screen (AC10)")
    func placement() {
        let screen = CGRect(x: 0, y: 0, width: 1_000, height: 800)
        let size = CGSize(width: 200, height: 150)
        // A … button in the middle: under it, right edges together.
        let button = CGRect(x: 500, y: 400, width: 26, height: 26)
        var placed = MenuModel.place(size: size, anchor: button, alignRight: true, visible: screen)
        #expect(placed.frame == CGRect(x: 326, y: 246, width: 200, height: 150) && !placed.scrolls)
        // The pointer near the bottom: above it.
        let low = CGRect(x: 300, y: 100, width: 0, height: 0)
        placed = MenuModel.place(size: size, anchor: low, alignRight: false, visible: screen)
        #expect(placed.frame.minY == 104 && placed.frame.minX == 300)
        // The pointer at the right edge: moved left to stay whole.
        let right = CGRect(x: 950, y: 500, width: 0, height: 0)
        placed = MenuModel.place(size: size, anchor: right, alignRight: false, visible: screen)
        #expect(placed.frame.maxX == 1_000)
        // Left of the screen: moved right.
        placed = MenuModel.place(size: size, anchor: CGRect(x: 50, y: 500, width: 26, height: 26), alignRight: true, visible: screen)
        #expect(placed.frame.minX == 0)
        // Taller than the screen: as tall as the screen, inside it, and it scrolls.
        placed = MenuModel.place(size: CGSize(width: 200, height: 2_000), anchor: button, alignRight: false, visible: screen)
        #expect(placed.frame.height == 800 && screen.contains(placed.frame) && placed.scrolls)
        // On a second screen with its own origin.
        let second = CGRect(x: -1_200, y: 200, width: 1_200, height: 700)
        placed = MenuModel.place(size: size, anchor: CGRect(x: -100, y: 220, width: 0, height: 0), alignRight: false, visible: second)
        #expect(second.contains(placed.frame))
        // An anchor below or above the visible area (a pop-up scrolled out of view, #249): the menu stays whole on the screen.
        for anchor in [CGRect(x: 300, y: -200, width: 150, height: 30), CGRect(x: 300, y: 1_000, width: 150, height: 30)] {
            placed = MenuModel.place(size: size, anchor: anchor, alignRight: false, visible: screen)
            #expect(screen.contains(placed.frame))
        }
    }
}
