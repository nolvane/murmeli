#if MURMELI_TOOLS
import AppKit
import MurmeliKit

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
            [MeetingAppChoice(bundleID: "com.example.calls", name: "Calls", playsSound: true),
             MeetingAppChoice(bundleID: "com.example.player", name: "Player", playsSound: true),
             MeetingAppChoice(bundleID: "com.example.chat", name: "Chat", playsSound: true)]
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
        if !shown("a call") || controller.offered != "com.example.calls" || controller.selection != "com.example.calls" {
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

        // Choosing another app on the card (as VoiceOver does, without a click) keeps it too.
        read(ended, 2)
        read(inCall, 4)
        controller.selection = "com.example.player"
        read(ended, 2)
        if !shown("app changed, call ended") { fail("meeting", "call", "a reminder whose app was changed went away with the call") }
        controller.cancel()

        // The menu's reminder takes the keys, as before.
        UIProbe.clearSeen()
        controller.showReminder()
        if UIProbe.seen["meeting.reminder.keys"] != ["takes"] { fail("meeting", "call", "the menu's reminder doesn't take the keys") }
        controller.cancel()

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
    }
}
#endif
