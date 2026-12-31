import AppKit
import MurmeliKit

/// Murmeli is a menu bar app, and a regular app with a Dock icon, ⌘Tab and its menus while one of its windows is open
/// (#149, D-76): the main window, Settings and the setup assistant. The dictation pill never counts and never takes
/// focus. Only the running app turns this on (`AppDelegate`); `demo`, `render-previews` and the command line tools
/// never show a Dock icon.
@MainActor
final class AppPresence {
    /// Set by the app at launch; nil in every other mode.
    static var shared: AppPresence?

    private var windows = OpenWindows()
    private var observers: [Int: [NSObjectProtocol]] = [:]
    /// The last other app that was in front; it comes back when the last window closes while Murmeli is in front.
    private var previousApp: NSRunningApplication?
    private var activationObserver: NSObjectProtocol?
    private let setRegular: (Bool) -> Void
    private let makeMenu: () -> NSMenu

    /// - Parameters:
    ///   - setRegular: switches the activation policy; `demo check` passes one that only records.
    ///   - makeMenu: the main menu shown while Murmeli is a regular app.
    init(setRegular: @escaping (Bool) -> Void, makeMenu: @escaping () -> NSMenu) {
        self.setRegular = setRegular
        self.makeMenu = makeMenu
        // Safari, Murmeli, Mail, Murmeli: closing Murmeli's last window brings back Mail, the app used last.
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let self, let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
                self.previousApp = app
            }
        }
    }

    /// The app in front, or the one that was before Murmeli when Murmeli is (#311, D-164).
    static var appInFront: String? {
        let front = NSWorkspace.shared.frontmostApplication
        if let front, front.processIdentifier != ProcessInfo.processInfo.processIdentifier { return front.bundleIdentifier }
        return shared?.previousApp?.bundleIdentifier
    }

    var showsInDock: Bool { windows.showsInDock }

    /// The app's own switch: regular with the main menu, or accessory and the previous app back in front.
    static func live(makeMenu: @escaping () -> NSMenu) -> AppPresence {
        var presence: AppPresence!
        presence = AppPresence(setRegular: { regular in
            if regular {
                NSApp.setActivationPolicy(.regular)
                NSApp.mainMenu = presence.makeMenu()
            } else {
                // The app you used before comes back, as when any app closes its last window; only while Murmeli is
                // in front, so a window closed in the background never takes the keyboard from the app you use.
                let wasActive = NSApp.isActive
                NSApp.setActivationPolicy(.accessory)
                if wasActive, let previous = presence.previousApp, !previous.isTerminated {
                    previous.activate()
                }
            }
        }, makeMenu: makeMenu)
        return presence
    }

    /// A Murmeli window was shown. Safe to call on every show.
    func shown(_ window: NSWindow) {
        let key = ObjectIdentifier(window).hashValue
        if observers[key] == nil {
            observers[key] = [
                NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window,
                                                       queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.closed(key) }
                },
            ]
        }
        if previousApp == nil {
            let front = NSWorkspace.shared.frontmostApplication
            if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier { previousApp = front }
        }
        if windows.opened(key) { setRegular(true) }
    }

    private func closed(_ key: Int) {
        observers.removeValue(forKey: key)?.forEach(NotificationCenter.default.removeObserver)
        if windows.closed(key) { setRegular(false) }
    }
}

/// The menus at the top of the screen while a Murmeli window is open (#149): the app menu, Edit and Window, so the
/// keyboard shortcuts of copy, paste, undo, close and quit reach the windows.
@MainActor
enum MainMenu {
    static func make(openSettings: Selector, target: AnyObject) -> NSMenu {
        let name = AppInfo.name
        let main = NSMenu()

        let app = NSMenu(title: name)
        let about = NSMenuItem(title: String(localized: "About \(name)"), action: #selector(AppMenuTarget.showAbout(_:)), keyEquivalent: "")
        about.target = target
        app.addItem(about)
        app.addItem(.separator())
        let settings = NSMenuItem(title: String(localized: "Settings…"), action: openSettings, keyEquivalent: ",")
        settings.target = target
        app.addItem(settings)
        app.addItem(.separator())
        app.addItem(withTitle: String(localized: "Hide \(name)"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let others = app.addItem(withTitle: String(localized: "Hide others"),
                                 action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        others.keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: String(localized: "Show all"), action: #selector(NSApplication.unhideAllApplications(_:)),
                    keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: String(localized: "Quit \(name)"), action: #selector(NSApplication.terminate(_:)),
                    keyEquivalent: "q")
        main.addItem(submenu(app, title: name))

        let edit = NSMenu(title: String(localized: "Edit"))
        edit.addItem(withTitle: String(localized: "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: String(localized: "Redo"), action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: String(localized: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: String(localized: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: String(localized: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: String(localized: "Delete"), action: #selector(NSText.delete(_:)), keyEquivalent: "")
        edit.addItem(withTitle: String(localized: "Select all"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(submenu(edit, title: edit.title))

        let window = NSMenu(title: String(localized: "Window"))
        window.addItem(withTitle: String(localized: "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)),
                       keyEquivalent: "m")
        window.addItem(withTitle: String(localized: "Zoom"), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        window.addItem(withTitle: String(localized: "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.addItem(.separator())
        window.addItem(withTitle: String(localized: "Bring all to front"),
                       action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        main.addItem(submenu(window, title: window.title))
        NSApp.windowsMenu = window
        return main
    }

    private static func submenu(_ menu: NSMenu, title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }
}

/// What the app menu's own items call.
@MainActor
@objc protocol AppMenuTarget {
    func showAbout(_ sender: Any?)
}
