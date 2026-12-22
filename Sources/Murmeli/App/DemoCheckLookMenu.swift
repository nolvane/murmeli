#if MURMELI_TOOLS
import AppKit
import MurmeliKit

/// Murmeli's own menu in `demo check` (#228, D-128): opened by real events on the unseen stage, at the pointer and under a …
/// button, moved through with the keys, chosen by click, Return and press-drag-release, closed by Esc and a click outside, kept
/// on its screen, scrolled when long, read by VoiceOver as a menu, and never taking the keyboard or activating Murmeli.
extension DemoCheck {
    static func checkLookMenu() async {
        var ran: [String] = []
        let edit = "Edit", off = "Compare", remove = "Remove"
        var count = 3
        let table = RowMenuTableView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        table.addTableColumn(NSTableColumn(identifier: .init("only")))
        table.rowActions = { _ in
            if count > 3 {
                return [(0..<count).map { number in RowAction(title: "Item \(number)") { ran.append("Item \(number)") } }]
            }
            return [[RowAction(title: edit, key: .edit) { ran.append(edit) }, RowAction(title: off, isOff: true) { ran.append(off) }],
                    [RowAction(title: remove, key: .delete, isDestructive: true) { ran.append(remove) }]]
        }
        // A paged window, which AppKit doesn't pull back onto a display (D-98).
        let window = PagedWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        scroll.documentView = table
        window.contentView = scroll
        WindowStage.center(window)
        window.orderFrontRegardless()
        window.makeFirstResponder(table)
        DemoMode.keepAlive.append(window)
        defer { window.close() }
        await pause(0.3)
        let point = NSPoint(x: 200, y: 300)
        let screenPoint = window.convertPoint(toScreen: point)

        // A right-click: at the pointer, open after a quick click, nothing run, the window keeps the keyboard (AC7, AC12, AC14).
        guard let menu = await rightClick(window, at: point) else { return fail("menus", "look menu", "a right-click opened no menu") }
        let card = menu.cardFrame
        if abs(card.minX - screenPoint.x) > 1 || card.maxY > screenPoint.y { fail("menus", "look menu", "opened at \(card), not at the pointer \(screenPoint)") }
        if let visible = WindowStage.visibleFrame(for: window), !visible.contains(card) { fail("menus", "look menu", "\(card) is not inside \(visible)") }
        if card.width < MenuModel.minimumWidth { fail("menus", "look menu", "\(card.width) pt wide") }
        if menu.window.isKeyWindow || NSApp.keyWindow === menu.window { fail("menus", "look menu", "the menu took the keyboard") }
        if window.firstResponder !== table { fail("menus", "look menu", "the window's keyboard focus moved") }
        if !ran.isEmpty { fail("menus", "look menu", "a quick right-click ran \(ran)") }

        // The keys (AC6, AC9): Down from nothing to the first item, past the item that is off and the divider, Up, End, Home;
        // typing goes to the item that starts so; Esc closes and runs nothing.
        func key(_ code: UInt16, _ characters: String = "") async {
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil, characters: characters,
                                               charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) else { return }
            NSApp.sendEvent(event)
            await pause(0.05)
        }
        var moves: [Int?] = []
        for code: UInt16 in [125, 125, 125, 126, 119, 115] {
            await key(code)
            moves.append(menu.highlighted)
        }
        if moves != [0, 3, 3, 0, 3, 0] { fail("menus", "look menu", "the arrows, Home and End went to \(moves)") }
        await key(15, "r")
        if menu.highlighted != 3 { fail("menus", "look menu", "typing r marked \(String(describing: menu.highlighted))") }
        await key(53)
        await pause(0.2)
        if menu.isOpen || !ran.isEmpty { fail("menus", "look menu", "Esc left it open (\(menu.isOpen)) or ran \(ran)") }
        if window.firstResponder !== table { fail("menus", "look menu", "after the menu closed, the keyboard focus was elsewhere") }

        // Return runs the marked item and closes.
        if let menu = await rightClick(window, at: point) {
            await key(125)
            await key(36)
            await pause(0.2)
            if menu.isOpen || ran != [edit] { fail("menus", "look menu", "Return ran \(ran), open \(menu.isOpen)") }
        } else { fail("menus", "look menu", "a second right-click opened no menu") }
        ran = []

        // A click on the item that is off does nothing and leaves it open; a click on Remove runs it (AC9).
        func click(_ index: Int, in menu: LookMenu) async {
            guard let item = menu.accessibilityItems().first(where: { $0.index == index }) else { return }
            let inside = menu.window.convertPoint(fromScreen: NSPoint(x: item.frame.midX, y: item.frame.midY))
            clicks += 1
            for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
                if let event = NSEvent.mouseEvent(with: type, location: inside, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: menu.window.windowNumber, context: nil, eventNumber: clicks, clickCount: 1,
                                                  pressure: type == .leftMouseDown ? 1 : 0) {
                    NSApp.postEvent(event, atStart: false)
                }
            }
            await pause(0.3)
        }
        if let menu = await rightClick(window, at: point) {
            await click(1, in: menu)
            if !menu.isOpen || !ran.isEmpty { fail("menus", "look menu", "a click on an item that is off ran \(ran) or closed it") }
            await click(3, in: menu)
            if menu.isOpen || ran != [remove] { fail("menus", "look menu", "a click on Remove ran \(ran), open \(menu.isOpen)") }
        } else { fail("menus", "look menu", "a right-click opened no menu for the clicks") }
        ran = []

        // A click outside closes it and runs nothing (AC7).
        if let menu = await rightClick(window, at: point) {
            await clickThroughApp(window, at: NSPoint(x: 500, y: 380))
            if menu.isOpen || !ran.isEmpty { fail("menus", "look menu", "a click outside left it open (\(menu.isOpen)) or ran \(ran)") }
        }

        // Another app coming in front closes it and runs nothing (AC7). On the stage the menu leaves the Mac's own clicks and apps
        // alone, as they are those of the person using it meanwhile: for this one step it watches them, and Finder stands in.
        LookMenu.watchesOtherAppsOnStage = true
        if let menu = await rightClick(window, at: point), let other = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first {
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didActivateApplicationNotification, object: NSWorkspace.shared,
                                                       userInfo: [NSWorkspace.applicationUserInfoKey: other])
            await pause(0.2)
            if menu.isOpen || !ran.isEmpty { fail("menus", "look menu", "another app in front left it open (\(menu.isOpen)) or ran \(ran)") }
        }
        LookMenu.watchesOtherAppsOnStage = false
        // Space after typing, once the typing is over, runs the marked item; Left does nothing.
        if let menu = await rightClick(window, at: point) {
            await key(15, "r")
            await key(123, String(UnicodeScalar(NSLeftArrowFunctionKey)!))
            if menu.highlighted != 3 || !menu.isOpen { fail("menus", "look menu", "Left after typing moved or closed the menu") }
            await pause(1.1)
            await key(49, " ")
            await pause(0.2)
            if ran != [remove] { fail("menus", "look menu", "Space after typing ran \(ran)") }
        }
        ran = []

        // Press, drag and release on Remove runs it (AC8); a Control-click opens it too.
        LookMenu.shown?.close()
        if let item = RowMenu({ table.rowActions(0) }).make().entries.indices.last {
            clicks += 1
            func mouse(_ type: NSEvent.EventType, _ at: NSPoint) -> NSEvent? {
                NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: window.windowNumber, context: nil, eventNumber: clicks, clickCount: 1,
                                   pressure: type == .rightMouseUp ? 0 : 1)
            }
            // Where Remove will be: the menu opens at the pointer with the same lines.
            let top = MenuModel.tops(RowMenu({ table.rowActions(0) }).content().entries).tops[item]
            let target = NSPoint(x: point.x + 40, y: point.y - top - MenuModel.itemHeight / 2)
            for event in [mouse(.rightMouseDown, point), mouse(.rightMouseDragged, target), mouse(.rightMouseUp, target)].compactMap({ $0 }) {
                NSApp.postEvent(event, atStart: false)
            }
            await pause(0.5)
            if ran != [remove] || LookMenu.shown != nil { fail("menus", "look menu", "press, drag and release ran \(ran)") }
        }
        ran = []
        if await rightClick(window, at: point, control: true) == nil { fail("menus", "look menu", "a Control-click opened no menu") }
        LookMenu.shown?.close()

        // At the stage's edges it stays whole: near the bottom right it opens above and to the left (AC10).
        if let visible = WindowStage.visibleFrame(for: window) {
            let corner = RowMenu({ table.rowActions(0) }).make()
            corner.show(anchor: CGRect(x: visible.maxX - 4, y: visible.minY + 4, width: 0, height: 0), alignRight: false, over: window)
            await pause(0.1)
            if !visible.contains(corner.cardFrame) || corner.cardFrame.minY < visible.minY + 4 {
                fail("menus", "look menu", "at the corner it opened at \(corner.cardFrame) in \(visible)")
            }
            corner.close()
            // A menu taller than the stage scrolls: as tall as the stage at most, and the keys scroll to the last item.
            count = Int(visible.height / MenuModel.itemHeight) + 10
            if let long = await rightClick(window, at: point) {
                if long.cardFrame.height > visible.height + 0.5 || !visible.contains(long.cardFrame) {
                    fail("menus", "look menu", "a long menu is \(long.cardFrame) in \(visible)")
                }
                await key(119)
                if long.highlighted != count - 1 || long.scrollOffset <= 0 { fail("menus", "look menu", "End did not scroll to the last item") }
                long.close()
            } else { fail("menus", "look menu", "a long menu did not open") }
            count = 3
        }

        // VoiceOver reads a menu of menu items, the one that is off as off, and presses like a click (AC13).
        if let menu = await rightClick(window, at: point), let view = menu.window.contentView {
            if view.accessibilityRole() != .menu { fail("menus", "voiceover", "the menu reads as \(String(describing: view.accessibilityRole()))") }
            let children = (view.accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }
            let read = children.map { "\($0.accessibilityRole()?.rawValue ?? "?") \($0.accessibilityLabel() ?? "") \($0.isAccessibilityEnabled())" }
            let expected = ["AXMenuItem \(edit) true", "AXMenuItem \(off) false", "AXMenuItem \(remove) true"]
            if read != expected { fail("menus", "voiceover", "the items read \(read)") }
            _ = children.first?.accessibilityPerformPress()
            await pause(0.2)
            if ran != [edit] || menu.isOpen { fail("menus", "voiceover", "pressing Edit ran \(ran)") }
        } else { fail("menus", "voiceover", "no menu") }
        LookMenu.shown?.close()
    }

    /// A row's … button opens the menu under it, right edges together (AC7).
    static func checkMoreButtonMenu(_ button: NSButton, _ part: String) async {
        LookMenu.shown?.close()
        button.performClick(nil)
        await pause(0.3)
        guard let menu = LookMenu.shown, let window = button.window else { return fail(part, "menu", "the … button opened no menu") }
        let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
        if abs(menu.cardFrame.maxX - frame.maxX) > 1 || menu.cardFrame.maxY > frame.minY {
            fail(part, "menu", "the … button's menu is at \(menu.cardFrame), the button at \(frame)")
        }
        menu.close()
    }
}
#endif
