import AppKit
import SwiftUI

extension DemoCheck {
    /// Minimizes `window` into the Dock and waits for the end of the Dock's animation, at most 5 s (#245, D-129); `true`
    /// when the window is minimized.
    static func minimizeAndWait(_ window: NSWindow?) async -> Bool {
        guard let window else { return false }
        var minimized = false
        let watch = NotificationCenter.default.addObserver(forName: NSWindow.didMiniaturizeNotification, object: window,
                                                           queue: .main) { _ in minimized = true }
        defer { NotificationCenter.default.removeObserver(watch) }
        window.miniaturize(nil)
        return await waitUntil(timeout: 5) { minimized && window.isMiniaturized }
    }

    /// `Murmeli demo restore-check` (#260, D-132): a minimized window comes back when it is shown again (#149, D-76), through
    /// the Dock's real restore. The Dock's restore now and then makes the app active, which no code of Murmeli's reaches,
    /// so this runs in Local CI's release stage, which may take the screen and keyboard, and not in the unseen UI checks
    /// (D-98). Twice on the stage beyond the displays with `show(activating: false)`, as the UI checks show windows, and
    /// twice on the display with `show(activating: true)`, the running app's own path. An activation is allowed here and
    /// only printed. Prints one line per failure (`FAIL restore …`) and exits 1 on any failure.
    static func runRestore(settings: AppSettings, history: HistoryStore) {
        DemoMode.onMenuRunLoop(after: 60) {
            fail("restore", "-", "did not finish within 60 s")
            finish("Restore check")
        }
        Task { @MainActor in
            let panes = DemoMode.samplePanes(settings: settings, history: history)
            let pid = ProcessInfo.processInfo.processIdentifier
            var activations = 0
            let observer = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                if app?.processIdentifier == pid { activations += 1 }
            }
            defer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }

            WindowStage.area = WindowStage.offscreen()
            NSApp.setActivationPolicy(.prohibited)
            await restoreRounds("stage", activating: false, makePane: panes)
            if activations > 0 {
                print("note: the Dock's restore made Murmeli the active app \(activations) times on the stage (allowed here, #260)")
            }

            // The running app's path: a regular app with a Dock icon while its windows are open (#149), on the display.
            WindowStage.area = nil
            NSApp.setActivationPolicy(.regular)
            let onStage = activations
            await restoreRounds("display", activating: true, makePane: panes)
            print("note: Murmeli became the active app \(activations - onStage) times on the display (its own path activates)")
            finish("Restore check")
        }
    }

    /// Opens the main window and Settings, then twice minimizes the main window and shows it again, and closes both.
    private static func restoreRounds(_ part: String, activating: Bool,
                                      makePane: @escaping (SettingsWindowController.Pane) -> AnyView) async {
        var switches: [Bool] = []
        let presence = AppPresence(setRegular: { switches.append($0) }, makeMenu: { NSMenu() })
        let previous = AppPresence.shared
        AppPresence.shared = presence
        defer { AppPresence.shared = previous }
        let main = HostingWindowController(title: "Main", size: NSSize(width: 400, height: 300),
                                           minimumSize: NSSize(width: 300, height: 200)) { Text(verbatim: "main") }
        let settingsWindow = SettingsWindowController(makePane: makePane)
        DemoMode.keepAlive.append(contentsOf: [main, settingsWindow] as [AnyObject])
        main.show(activating: activating)
        settingsWindow.show(.general, activating: false)
        await pause(0.4)
        var restored = false
        let watch = NotificationCenter.default.addObserver(forName: NSWindow.didDeminiaturizeNotification, object: main.window,
                                                           queue: .main) { _ in restored = true }
        defer { NotificationCenter.default.removeObserver(watch) }
        for round in 1...2 {
            restored = false
            if !(await minimizeAndWait(main.window)) {
                fail("restore", part, "round \(round): the window wasn't minimized within 5 s")
                continue
            }
            if !presence.showsInDock { fail("restore", part, "round \(round): a minimized window took the Dock icon away") }
            main.show(activating: activating)
            if !(await waitUntil(timeout: 5) { restored && main.window?.isMiniaturized == false }) {
                fail("restore", part, "round \(round): showing the window again left it minimized")
            }
            await pause(0.2)
            if main.window?.isVisible != true { fail("restore", part, "round \(round): the restored window isn't visible") }
            if switches != [true] { fail("restore", part, "round \(round): switches \(switches), expected [true]") }
        }
        main.close()
        settingsWindow.window?.close()
        await pause(0.2)
        if switches != [true, false] { fail("restore", part, "switches \(switches), expected [true, false] after both closed") }
    }
}
