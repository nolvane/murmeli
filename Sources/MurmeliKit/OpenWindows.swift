/// Which of Murmeli's windows are open (#149, D-76): while one is, Murmeli is a regular app with a Dock icon and
/// menus; when the last one closes, it is a menu bar app again. A minimized or hidden window still counts as open;
/// only closing it counts as closed. The dictation pill, menus, popovers and Sparkle's window are never tracked.
public struct OpenWindows: Equatable, Sendable {
    private var open: Set<Int> = []

    public init() {}

    /// Whether Murmeli shows its Dock icon and menus.
    public var showsInDock: Bool { !open.isEmpty }

    /// A window shown (again); returns whether the Dock icon has to appear now.
    @discardableResult
    public mutating func opened(_ id: Int) -> Bool {
        let before = showsInDock
        open.insert(id)
        return !before && showsInDock
    }

    /// A window closed; returns whether the Dock icon has to go now.
    @discardableResult
    public mutating func closed(_ id: Int) -> Bool {
        let before = showsInDock
        open.remove(id)
        return before && !showsInDock
    }
}
