#if MURMELI_TOOLS
import AppKit
import MurmeliKit
import SwiftUI

extension DemoCheck {
    /// #226 (D-119): a call noticed in another app shows the meeting reminder by itself, with that app chosen and without
    /// taking the keys; it goes away when the call ends unless touched, comes once per call, and never while Murmeli is busy,
    /// for its own microphone, for an app that only listens, or with the switch off. Stand-in reads, no Core Audio.
    static func checkCallOffer(_ controller: MeetingController, settings: AppSettings, recorded: MeetingSession) async {
        // The switch is on by default, in General, and syncs between Macs.
        if !settings.offerMeetings { fail("meeting", "call", "offering is off on a new installation") }
        if settings.syncedValues()["offerMeetings"] != "true" { fail("meeting", "call", "the switch isn't synced") }
        settings.applySynced("offerMeetings", "false")
        if settings.offerMeetings { fail("meeting", "call", "a synced value doesn't turn the switch off") }
        settings.offerMeetings = true
        // The automatic stop's switch too (#264, D-135).
        if !settings.stopMeetingsAtCallEnd { fail("meeting", "auto stop", "the automatic stop is off on a new installation") }
        if settings.syncedValues()["stopMeetingsAtCallEnd"] != "true" { fail("meeting", "auto stop", "the switch isn't synced") }
        settings.applySynced("stopMeetingsAtCallEnd", "false")
        if settings.stopMeetingsAtCallEnd { fail("meeting", "auto stop", "a synced value doesn't turn the switch off") }
        settings.stopMeetingsAtCallEnd = true
        guard MeetingController.canNoticeCalls else { return }

        let calls = CallWatcher(own: "app.murmeli.check", meetingApps: ["com.example.calls"], readsCoreAudio: false)
        controller.runningApps = {
            [MeetingAppChoice(bundleID: "com.example.calls", name: "Calls"),
             MeetingAppChoice(bundleID: "com.example.player", name: "Player"),
             MeetingAppChoice(bundleID: "com.example.chat", name: "Chat")]
        }
        var dictating = false
        calls.isBusy = { controller.isShown || dictating }
        calls.offer = { controller.offer($0) }
        calls.withdraw = { controller.withdrawOffer() }
        controller.onAnswer = { calls.answered() }
        defer {
            controller.runningApps = { MeetingAppChoice.running() }
            controller.onAnswer = {}
            calls.isOn = false
            controller.cancel()
        }
        calls.isOn = true
        let both = CallDetector.Activity(input: true, output: true)
        let inCall = ["com.example.calls": both, "com.example.player": CallDetector.Activity(input: false, output: true)]
        let ended = ["com.example.player": CallDetector.Activity(input: false, output: true)]
        var clock = Date()
        func read(_ apps: [String: CallDetector.Activity], _ times: Int, camera: Bool = false) {
            for _ in 0..<times {
                clock += CallWatcher.interval
                calls.take(apps, at: clock, camera: camera)
            }
        }
        func shown(_ part: String) -> Bool {
            if case .reminder = controller.stage { return true }
            if controller.isShown { fail("meeting", "call", "\(part): shows something other than the reminder") }
            return false
        }

        UIProbe.clearSeen()
        read(inCall, 4)
        if !shown("a call") || controller.offered != "com.example.calls" || controller.app?.bundleID != "com.example.calls" {
            return fail("meeting", "call", "a call wasn't offered with its app chosen (offered \(controller.offered ?? "none"))")
        }
        if UIProbe.seen["meeting.reminder.keys"] != ["leaves"] {
            fail("meeting", "call", "the offered reminder takes the keys from the call")
        }
        await pause(0.3)
        checkMeetingPanel(controller, "offered reminder")
        read(ended, 2)
        if shown("call ended") { fail("meeting", "call", "the untouched reminder stays after the call ended") }

        // Cancel: not again for this call; the next call is offered again.
        read(inCall, 4)
        if !shown("next call") { fail("meeting", "call", "the next call wasn't offered") }
        controller.cancel()
        read(inCall, 10)
        if shown("after Cancel") { fail("meeting", "call", "the reminder came back for the same call after Cancel") }

        // A click on the card: it stays when the call ends.
        read(ended, 2)
        read(inCall, 4)
        if let panel = controller.panelForChecks, shown("touched"),
           let click = NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: 4, y: 4), modifierFlags: [],
                                          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                                          context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
            panel.sendEvent(click)
            read(ended, 2)
            if !shown("touched, call ended") { fail("meeting", "call", "a reminder that was clicked went away with the call") }
        } else {
            fail("meeting", "call", "the third call wasn't offered")
        }
        controller.cancel()

        // The menu's reminder takes the keys, as before.
        UIProbe.clearSeen()
        controller.showReminder()
        if UIProbe.seen["meeting.reminder.keys"] != ["takes"] { fail("meeting", "call", "the menu's reminder doesn't take the keys") }
        controller.cancel()

        // #311 (D-164): the menu's card names the app it finds, with the offer switch on and off.
        await checkRecognizedApp(controller, calls)

        // While Murmeli dictates: nothing; a call still going on is offered afterwards.
        read(ended, 2)
        dictating = true
        read(inCall, 6)
        if shown("dictating") { fail("meeting", "call", "a call was offered while Murmeli dictates") }
        dictating = false
        read(inCall, 1)
        if !shown("after dictating") { fail("meeting", "call", "a call going on wasn't offered after the dictation") }
        controller.cancel()

        // Murmeli's own microphone, an app that only listens, and a voice message of a few seconds never count.
        read(ended, 2)
        read(["app.murmeli.check": both], 6)
        read(["com.example.calls": CallDetector.Activity(input: true, output: false)], 6)
        read(["com.example.calls": both], 1)
        read(ended, 4)
        if shown("not a call") { fail("meeting", "call", "a reminder appeared for something that isn't a call") }

        // #310 (D-163): a voice chat in an app that isn't a meeting app brings nothing with the camera off, nor right after a
        // dictation; a camera switched on brings the reminder for it, and its going off leaves the card.
        read(ended, 2)
        let chat = ["com.example.chat": both]
        read(chat, 8)
        if shown("voice chat") { fail("meeting", "call", "a voice chat without a camera was offered") }
        dictating = true
        read(chat, 3)
        dictating = false
        read(chat, 3)
        if shown("voice chat after dictating") { fail("meeting", "call", "a voice chat was offered after a dictation") }
        read(chat, 1, camera: true)
        if !shown("camera on") || controller.offered != "com.example.chat" {
            fail("meeting", "call", "a call with the camera on wasn't offered in an app Murmeli doesn't know")
        }
        read(chat, 2)
        if !shown("camera off again") { fail("meeting", "call", "the reminder went away with the camera") }
        controller.cancel()
        read(chat, 3, camera: true)
        if shown("camera after Cancel") { fail("meeting", "call", "the reminder came back with the camera after Cancel") }

        // A recording started before the call: nothing offered while its bar is shown, and the call going on isn't offered
        // once the bar has closed.
        read(ended, 2)
        controller.present(recorded)
        read(inCall, 6)
        if case .reminder = controller.stage { fail("meeting", "call", "a call was offered while a meeting's bar is shown") }
        controller.cancel()
        read(inCall, 6)
        if shown("after a recording") { fail("meeting", "call", "the call was offered again after its recording") }

        // #264 (D-135, AC13): following a meeting's app hands its flags to the meeting (a failed read as not known) and keeps
        // the offer's state, so the call still running after its meeting stopped isn't offered again; the next call is.
        read(ended, 2)
        read(inCall, 4)
        if !shown("before a meeting") { fail("meeting", "auto stop", "a call wasn't offered before its meeting") }
        controller.cancel()
        var handed: [CallDetector.Activity?] = []
        calls.onMeetingActivity = { handed.append($0) }
        calls.meetingApp = "com.example.calls"
        calls.takeForMeeting(inCall)
        calls.takeForMeeting(nil)
        calls.takeForMeeting(ended)
        let none = CallDetector.Activity(input: false, output: false)
        if handed != [both, nil, none] { fail("meeting", "auto stop", "the meeting got \(handed)") }
        calls.meetingApp = nil
        read(inCall, 6)
        if shown("after an automatic stop") { fail("meeting", "auto stop", "the call was offered again after its meeting") }
        read(ended, 2)
        read(inCall, 4)
        if !shown("next call after a meeting") { fail("meeting", "auto stop", "the next call wasn't offered after a meeting") }
        controller.cancel()

        // Turning the switch off takes an offered reminder away; then nothing.
        read(ended, 2)
        read(inCall, 4)
        if !shown("before switching off") { fail("meeting", "call", "a call wasn't offered before the switch was turned off") }
        calls.isOn = false
        if shown("switched off with a reminder") { fail("meeting", "call", "the offered reminder stays after the switch is turned off") }
        read(inCall, 6)
        if shown("switched off") { fail("meeting", "call", "a call was offered with the switch off") }
        // With the offer switch off, a meeting's app is still followed (#264, AC10).
        handed = []
        calls.meetingApp = "com.example.calls"
        calls.takeForMeeting(ended)
        calls.meetingApp = nil
        calls.onMeetingActivity = { _ in }
        if handed != [none] { fail("meeting", "auto stop", "with offering off the meeting got \(handed)") }
        await checkRecognizedApp(controller, calls)
    }

    /// The menu's card finds its app (#311, D-164) from stand-in reads: Start waits for the first answer, but not for ever; one
    /// call, two of them, one that starts while the card is shown, sound only, Safari and nothing; nothing after it closed.
    private static func checkRecognizedApp(_ controller: MeetingController, _ calls: CallWatcher) async {
        let part = calls.isOn ? "recognized app" : "recognized app, offering off"
        let both = CallDetector.Activity(input: true, output: true), sound = CallDetector.Activity(input: false, output: true)
        let none = CallDetector.Activity(input: false, output: false)
        var clock = Date()
        var front: String?
        var follows: [Bool] = []
        calls.front = { front }
        calls.recognized = { controller.recognized($0) }
        controller.followCard = { follows.append($0); calls.followCard($0) }
        controller.lookLimit = 0.3
        defer {
            controller.cancel()
            controller.followCard = nil
            controller.lookLimit = 3
            calls.recognized = { _ in }
            calls.front = { AppPresence.appInFront }
        }
        func expect(_ app: String?, _ apps: [String: CallDetector.Activity], web: CallDetector.Activity? = nil, _ what: String) {
            clock += CallWatcher.interval
            calls.takeForCard(apps, web: web ?? none, at: clock)
            if controller.app?.bundleID != app {
                fail("meeting", part, "\(what): \(controller.app?.bundleID ?? "only the microphone"), expected \(app ?? "only the microphone")")
            }
        }
        controller.showReminder()
        if !controller.looking { fail("meeting", part, "Start doesn't wait for the first answer") }
        controller.start()
        if controller.startError != nil { fail("meeting", part, "Start did something before the first answer") }
        await pause(0.6)
        if controller.looking { fail("meeting", part, "Start still waits although no answer came") }
        expect(nil, [:], "no app")
        expect("com.example.player", ["com.example.player": sound], "sound only")
        expect(nil, ["com.example.player": sound], web: both, "a call in Safari")
        expect("com.example.calls", ["com.example.player": sound, "com.example.calls": both], "a call that started meanwhile")
        expect("com.example.calls", ["com.example.chat": both, "com.example.calls": both], "the longer of two calls")
        front = "com.example.chat"
        expect("com.example.chat", ["com.example.chat": both, "com.example.calls": both], "the call in front")
        // One read without the call, as on a device change, keeps the app; a second one ends it.
        expect("com.example.chat", ["com.example.calls": both], "the call quiet once")
        expect("com.example.calls", ["com.example.calls": both], "the call quiet twice")
        expect("com.example.chat", ["com.example.chat": both, "com.example.calls": both], "the call in front again")
        // A failed read changes nothing, and opening the card again starts afresh.
        calls.takeForCard(nil, web: none, at: clock)
        if controller.app?.bundleID != "com.example.chat" { fail("meeting", part, "a failed read changed the app") }
        controller.showReminder()
        if !controller.looking || controller.app != nil { fail("meeting", part, "the card opened again keeps the old app") }
        front = nil
        expect("com.example.calls", ["com.example.calls": both], "opened again")
        if controller.looking { fail("meeting", part, "Start waits although the answer came") }
        controller.cancel()
        if follows != [true, false, true, false] { fail("meeting", part, "the card was followed as \(follows)") }
        calls.takeForCard(["com.example.chat": both], web: none, at: clock)
        if controller.app?.bundleID == "com.example.chat" { fail("meeting", part, "read on after the card closed") }
    }

    /// VoiceOver on the card (#311, AC15): the headline, the app, and both buttons by name, read as assistive apps read them.
    static func checkReminderVoiceOver(_ controller: MeetingController) async {
        guard let frame = controller.panelForChecks?.frame else { return fail("meeting", "reminder", "no panel for VoiceOver") }
        // On the main thread: macOS answers an app's questions about itself on the thread that asks, and SwiftUI needs that one.
        func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(element, name as CFString, &value)
            return value
        }
        var read: [String] = []
        func walk(_ element: AXUIElement, _ depth: Int) {
            read += [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].compactMap { value(element, $0) as? String }
            guard depth < 20 else { return }
            for child in value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] { walk(child, depth + 1) }
        }
        let app = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)
        let texts = [String(localized: "Let everyone know you are recording"), "Calls", String(localized: "Start recording"),
                     String(localized: "Close")]
        // macOS lists a new window for assistive apps when it gets to it, so the card is asked for until it is there.
        var status = AXError.success
        var sizes: [CGSize] = []
        let whole = await waitUntil(timeout: 5) {
            read = []
            sizes = []
            var windows: CFTypeRef?
            status = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windows)
            for window in windows as? [AXUIElement] ?? [] {
                var size = CGSize.zero
                if let raw = value(window, kAXSizeAttribute) { AXValueGetValue(raw as! AXValue, .cgSize, &size) }
                sizes.append(size)
                if abs(size.width - frame.width) < 1, abs(size.height - frame.height) < 1 { walk(window, 0) }
            }
            return texts.allSatisfy { text in read.contains { $0.contains(text) } }
        }
        if !whole {
            fail("meeting", "reminder", "VoiceOver reads \(read), expected \(texts); the card is \(frame.size), macOS answered "
                 + "\(status.rawValue) with windows of \(sizes)")
        }
    }

    /// Telling the speakers apart in Settings → General (#311, AC11 to AC13): the stored value kept, the download named first
    /// and begun only by turning the switch on, then said while it runs and when it failed, and no note once the model is there.
    static func checkMeetingSpeakers(settings: AppSettings) async {
        guard SpeakerSeparator.isSupported else { return }
        let before = settings.meetingSpeakers
        defer { settings.meetingSpeakers = before }
        struct Refused: Error {}
        for (works, stored) in [(true, false), (false, false), (true, true)] {
            settings.meetingSpeakers = stored
            var downloads = 0
            let speakers = SpeakerSeparator(standIn: {
                downloads += 1
                try await Task.sleep(for: .seconds(0.5))
                if !works { throw Refused() }
            })
            UIProbe.reset()
            let controller = SettingsWindowController { _ in
                AnyView(GeneralPane(settings: settings, permissions: Permissions(preview: .authorized, accessibility: true), speakers: speakers))
            }
            DemoMode.keepAlive.append(contentsOf: [speakers, controller] as [AnyObject])
            controller.show(.general, activating: false)
            await pause(0.6)
            func says(_ text: String) -> Bool { UIProbe.frames["settings.help"]?.keys.contains { $0.contains(text) } == true }
            if UIProbe.count("general.meetingSpeakers") != 1 { fail("settings", "speakers", "no switch in General") }
            if settings.meetingSpeakers != stored { fail("settings", "speakers", "showing the page changed the stored value") }
            if !says("35") { fail("settings", "speakers", "the switch doesn't name the download's size") }
            if downloads != 0 { fail("settings", "speakers", "the model downloads before the switch is turned on") }
            defer { controller.window?.close() }
            guard !stored else { continue }
            UIProbe.reset()
            // Turning it on, as the switch does.
            GeneralPane.turnSpeakers(on: true, settings: settings, separator: speakers)
            await pause(0.2)
            if !settings.meetingSpeakers || downloads != 1 || speakers.state != .downloading {
                fail("settings", "speakers", "turned on: \(settings.meetingSpeakers), \(downloads) downloads, \(speakers.state)")
            }
            if !says("Downloading the speaker model") { fail("settings", "speakers", "the download isn't said") }
            UIProbe.reset()
            _ = await waitUntil(timeout: 3) { speakers.state != .downloading }
            if works ? speakers.state != .ready : { if case .failed = speakers.state { false } else { true } }() {
                fail("settings", "speakers", "after the download \(speakers.state)")
            }
            await pause(0.3)
            // Ready: the switch stands without a note (#225); failed: it says so.
            if says("could not be downloaded") == works || says("speaker model once") || says("Downloading the speaker model") {
                fail("settings", "speakers", "after the download the notes are \(UIProbe.frames["settings.help"]?.keys.sorted() ?? [])")
            }
        }
    }
}
#endif
