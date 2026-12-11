import MurmeliKit
import Testing

@Suite("Open windows and the Dock icon (#149, D-76)")
struct OpenWindowsTests {
    @Test("No window: menu bar app only")
    func none() {
        #expect(!OpenWindows().showsInDock)
    }

    @Test("The first window shows the Dock icon, the last one closed takes it away")
    func firstAndLast() {
        var windows = OpenWindows()
        let first = windows.opened(1)
        #expect(first)
        #expect(windows.showsInDock)
        let second = windows.opened(2)
        #expect(!second)
        let oneClosed = windows.closed(1)
        #expect(!oneClosed)
        #expect(windows.showsInDock)
        let lastClosed = windows.closed(2)
        #expect(lastClosed)
        #expect(!windows.showsInDock)
    }

    @Test("Showing a window again or closing one twice changes nothing")
    func repeats() {
        var windows = OpenWindows()
        windows.opened(1)
        let again = windows.opened(1)
        #expect(!again)
        let closed = windows.closed(1)
        #expect(closed)
        let twice = windows.closed(1)
        #expect(!twice)
        let unknown = windows.closed(7)
        #expect(!unknown)
        #expect(!windows.showsInDock)
    }
}
