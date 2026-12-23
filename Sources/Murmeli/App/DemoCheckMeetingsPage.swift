#if MURMELI_TOOLS
import AppKit
import MurmeliKit
import SwiftUI

extension DemoCheck {
    /// The Meetings page (#240, D-122): after Notes in the sidebar and reopened on; only the recorded meetings of the notes
    /// folder, newest first, also renamed, with an edited heading or in another language, and Notes without them; nothing
    /// in the folder changed by looking; search; Record meeting… and Stop meeting; a meeting's file appearing and growing;
    /// the bar's Open showing the meeting; the empty page, a gone folder and 400 files.
    static func checkMeetingsPage(_ main: DemoMode.SampleMain, settings: AppSettings) async {
        let folder = main.folder
        let notesFolder = settings.notesFolder
        let toggle = main.meetingAction.toggle
        defer {
            settings.notesFolder = notesFolder
            main.meetingAction.toggle = toggle
            main.meetingAction.busy = false
        }
        settings.notesFolder = folder.path
        func show(_ section: MainSection) async {
            UIProbe.reset()
            main.model.section = section
            await pause(0.6)
        }
        func listed() -> [String] {
            if case .notes(let list) = main.notes.state { return list.map(\.fileName) }
            return []
        }
        func write(_ text: String, _ url: URL) { try? Data(text.utf8).write(to: url) }
        func snapshot(_ folder: URL) -> [String: Date] {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            return Dictionary(uniqueKeysWithValues: names.map { name in
                (name, (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(name).path))?[.modificationDate] as? Date ?? .distantPast)
            })
        }

        // AC1: after Notes, named in this language; the window reopens on it when it was shown last.
        if Array(MainSection.app.prefix(3)) != [.history, .notes, .meetings] {
            fail("main", "meetings", "the sidebar's sections are \(MainSection.app.map(\.rawValue))")
        }
        let defaults = ThrowawayDefaults.make(prefix: "murmeli.check.meetings.section")
        MainWindowModel(defaults: defaults).section = .meetings
        if MainWindowModel(defaults: defaults).section != .meetings { fail("main", "meetings", "the window doesn't reopen on Meetings") }

        // AC2, AC4, AC15: only the meetings, newest first; looking at one and leaving changes no file.
        let before = snapshot(folder)
        await show(.meetings)
        let meetings = DemoMode.sampleMeetingNames
        if listed() != meetings || UIProbe.count(NotesView.rowIdentifier) != meetings.count {
            fail("main", "meetings", "listed \(listed()), \(UIProbe.count(NotesView.rowIdentifier)) rows, expected \(meetings)")
        }
        if UIProbe.frames["page.title"]?[String(localized: "Meetings")] == nil { fail("main", "meetings", "the page isn't named Meetings") }
        let first = folder.appendingPathComponent(meetings[0])
        main.notes.requested = first
        _ = await waitUntil { main.notes.detail.shownURL == first && main.notes.detail.content == .note }
        // #272 (D-138): a meeting reads like a note: its title without "#", each speaker's name in bold without "**".
        await pause(0.4)
        if let window = main.controller.window, let editor = views(of: NoteTextViewWithCopy.self, in: window.contentView).first,
           let storage = editor.textStorage {
            let text = storage.string as NSString
            if text.hasPrefix("#") || text.range(of: "**").location != NSNotFound {
                fail("main", "meetings", "the meeting shows Markdown signs: \(text.substring(to: min(60, text.length)))")
            }
            let name = text.range(of: "Ich (0:00)")
            let font = name.location == NSNotFound ? nil : storage.attribute(.font, at: name.location, effectiveRange: nil) as? NSFont
            let time = name.location == NSNotFound ? nil : storage.attribute(.font, at: name.location + 5, effectiveRange: nil) as? NSFont
            if font?.fontDescriptor.symbolicTraits.contains(.bold) != true || time?.fontDescriptor.symbolicTraits.contains(.bold) == true {
                fail("main", "meetings", "the speaker's name isn't bold, or its time is: \(String(describing: font)), \(String(describing: time))")
            }
        } else {
            fail("main", "meetings", "no editor for the meeting")
        }
        // AC6: shown ready to read and edit, as a note is.
        if main.notes.detail.content != .note || main.notes.detail.text != (try? String(contentsOf: first, encoding: .utf8)) {
            fail("main", "meetings", "the meeting shows \(main.notes.detail.content), not its text")
        }
        // D-155: a meeting recorded before #272 is shown the same way, its file as it was; an edit is saved to that file.
        let older = folder.appendingPathComponent(meetings[1])
        let olderText = (try? String(contentsOf: older, encoding: .utf8)) ?? ""
        main.notes.requested = older
        _ = await waitUntil { main.notes.detail.shownURL == older && main.notes.detail.content == .note }
        await pause(0.4)
        let shownOlder = main.controller.window.flatMap { views(of: NoteTextViewWithCopy.self, in: $0.contentView).first }
        let nameFont = shownOlder.flatMap { editor -> NSFont? in
            let name = (editor.string as NSString).range(of: "Anna (0:09)")
            return name.location == NSNotFound ? nil : editor.textStorage?.attribute(.font, at: name.location, effectiveRange: nil) as? NSFont
        }
        if !olderText.hasPrefix("# ") || !olderText.contains("**Anna**") { fail("main", "meetings", "the older sample has no signs to hide") }
        if shownOlder?.string.hasPrefix("Besprechung") != true || shownOlder?.string.contains("**") != false
            || nameFont?.fontDescriptor.symbolicTraits.contains(.bold) != true {
            fail("main", "meetings", "an older meeting shows \(shownOlder?.string.prefix(60) ?? "no editor"), name \(String(describing: nameFont))")
        }
        if main.notes.detail.hasUnsavedChanges { fail("main", "meetings", "an older meeting only looked at counts as changed") }
        await show(.history)
        if snapshot(folder) != before { fail("main", "meetings", "looking at a meeting changed the folder: \(snapshot(folder).keys.sorted())") }
        await show(.notes)
        if !Set(listed()).isDisjoint(with: meetings) || listed().count != DemoMode.sampleNoteNames.count {
            fail("main", "meetings", "Notes lists \(listed())")
        }

        // D-155: an edit to an older meeting goes to its file, once, also with a sign typed by hand; then as it was.
        await show(.meetings)
        main.notes.requested = older
        _ = await waitUntil { main.notes.detail.shownURL == older && main.notes.detail.content == .note }
        let edited = main.notes.detail.text + "\n**Bo** (0:20): Danke.\n"
        main.notes.detail.text = edited
        let savedOlder = main.notes.detail.save()
        let onDisk = (try? String(contentsOf: older, encoding: .utf8)) ?? ""
        if !savedOlder || main.notes.detail.hasUnsavedChanges || onDisk.hasPrefix("#") || onDisk.contains("**Anna**")
            || !onDisk.contains("**Bo** (0:20)") || !onDisk.contains("Anna (0:09): Ich kann ab acht Uhr helfen.") {
            fail("main", "meetings", "an edited older meeting was saved as \(onDisk.prefix(200))")
        }
        // Leaving names the file after its first line; the sample goes back as it was.
        await show(.history)
        for name in snapshot(folder).keys where before[name] == nil { try? FileManager.default.removeItem(at: folder.appendingPathComponent(name)) }
        write(olderText, older)

        // AC3: a meeting renamed, with its heading edited and English names, is still one.
        let renamed = folder.appendingPathComponent("2026-12-11 08.15 Budget review.md")
        write("Budget review with the team\n\n**Me** (0:00): Let's start the kickoff.\n\n**Others** (0:04): Fine.\n", renamed)
        await show(.meetings)
        main.notes.reload()
        _ = await waitUntil { listed().contains(renamed.lastPathComponent) }
        if listed() != [renamed.lastPathComponent] + meetings { fail("main", "meetings", "after a renamed meeting: \(listed())") }
        // AC6: search finds a meeting by its text.
        main.notes.search("kickoff")
        _ = await waitUntil { main.notes.matches != nil }
        if main.notes.matches != [renamed.lastPathComponent] { fail("main", "meetings", "the search found \(main.notes.matches?.sorted() ?? [])") }
        main.notes.search("")

        // AC10: the bar's Open asks for a meeting and shows Meetings, as the app does, also from Notes, which leaves it to
        // Meetings; and while Meetings is shown.
        await show(.notes)
        main.notes.requested = renamed
        main.model.section = .meetings
        _ = await waitUntil { main.notes.detail.shownURL == renamed && main.notes.kind == .meetings }
        await pause(0.4)
        if main.notes.kind != .meetings || main.notes.detail.shownURL != renamed || main.notes.requested != nil {
            fail("main", "meetings", "Open from Notes showed \(main.notes.detail.shownURL?.lastPathComponent ?? "nothing") on \(main.notes.kind)")
        }
        main.notes.requested = first
        _ = await waitUntil { main.notes.detail.shownURL == first }
        if main.notes.detail.shownURL != first || main.notes.requested != nil {
            fail("main", "meetings", "Open showed \(main.notes.detail.shownURL?.lastPathComponent ?? "nothing")")
        }
        // AC9: a meeting's file appears at the top once it is made, and grows in the note shown while you don't type.
        let live = folder.appendingPathComponent("2026-12-12 07.00 Meeting.md")
        write("Meeting, 12 December 2026\n\nMe (0:00): First words.\n", live)
        main.noteStore.changed(live)
        _ = await waitUntil { listed().first == live.lastPathComponent }
        if listed().first != live.lastPathComponent { fail("main", "meetings", "a new meeting's file isn't listed first: \(listed())") }
        main.notes.requested = live
        _ = await waitUntil { main.notes.detail.shownURL == live && main.notes.detail.content == .note }
        write("Meeting, 12 December 2026\n\nMe (0:00): First words.\n\nOthers (0:31): More words.\n", live)
        main.noteStore.changed(live)
        _ = await waitUntil { main.notes.detail.text.contains("More words.") }
        if !main.notes.detail.text.contains("More words.") { fail("main", "meetings", "the meeting shown didn't grow") }
        await checkLiveNote(main, live: live, write: write)

        // AC7, AC8: Record meeting… calls the menu's toggle; while one records, the button says Stop meeting.
        var toggled = 0
        main.meetingAction.toggle = { toggled += 1 }
        await show(.history)
        await show(.meetings)
        if UIProbe.values["meetings.record"] != "record" { fail("main", "meetings", "the button showed \(UIProbe.values["meetings.record"] ?? "nothing")") }
        if let window = main.controller.window, let frame = UIProbe.frames["page.action"]?["record"] {
            await clickInFront(window, at: NSPoint(x: frame.midX, y: window.frame.height - frame.midY))
            if toggled != 1 { fail("main", "meetings", "Record meeting… called the toggle \(toggled) times") }
            main.meetingAction.busy = true
            await pause(0.3)
            if UIProbe.values["meetings.record"] != "stop" { fail("main", "meetings", "no Stop meeting while one records") }
            await clickInFront(window, at: NSPoint(x: frame.midX, y: window.frame.height - frame.midY))
            if toggled != 2 { fail("main", "meetings", "Stop meeting called the toggle \(toggled - 1) times") }
            main.meetingAction.busy = false
        } else {
            fail("main", "meetings", "no Record meeting… button")
        }

        // AC5: a folder with only meetings shows Notes' empty page. AC11, AC12: Meetings empty and gone.
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-check-meetings-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let only = base.appendingPathComponent("Only meetings", isDirectory: true)
        DemoMode.writeSampleNotes(to: only, names: [])
        settings.notesFolder = only.path
        await show(.notes)
        if main.notes.state != .empty || UIProbe.count(NotesView.emptyIdentifier) != 1 {
            fail("main", "meetings", "Notes with only meetings shows \(main.notes.state)")
        }
        let empty = base.appendingPathComponent("Empty", isDirectory: true)
        DemoMode.writeSampleNotes(to: empty, names: DemoMode.sampleNoteNames, meetings: false)
        settings.notesFolder = empty.path
        await show(.meetings)
        if main.notes.state != .empty || UIProbe.count(NotesView.meetingsEmptyIdentifier) != 1 || UIProbe.count("meetings.emptyRecord") != 1 {
            fail("main", "meetings", "without meetings the page shows \(main.notes.state), \(UIProbe.seen.keys.sorted())")
        }
        UIProbe.reset()
        settings.notesFolder = base.appendingPathComponent("Gone").path
        await pause(0.6)
        if main.notes.state != .missing || UIProbe.count(NotesView.meetingsMissingIdentifier) != 1 {
            fail("main", "meetings", "with the folder gone the page shows \(main.notes.state)")
        }

        // AC13: 400 notes and meetings, the meetings listed off the main thread, without holding it.
        let many = base.appendingPathComponent("Many", isDirectory: true)
        DemoMode.writeSampleNotes(to: many, names: (0..<200).map { String(format: "2026-11-%02d 10.%02d Notiz %d.md", $0 % 28 + 1, $0 % 60, $0) },
                                  meetings: false)
        for index in 0..<200 {
            write("Meeting \(index)\n\nMe (0:00): Words \(index).\n",
                  many.appendingPathComponent(String(format: "2026-10-%02d 09.%02d Meeting %d.md", index % 28 + 1, index % 60, index)))
        }
        let started = Date()
        settings.notesFolder = many.path
        while listed().count != 200, Date().timeIntervalSince(started) < 3 { await pause(0.1) }
        let took = Date().timeIntervalSince(started)
        if listed().count != 200 {
            fail("main", "meetings", "200 of 400 files were not listed as meetings: \(listed().count)")
        } else if took > 2 {
            fail("main", "meetings", String(format: "400 notes and meetings took %.1f s", took))
        }
        await show(.history)
    }

    /// #275 (D-139): a recording meeting's note is read-only with one line saying why, follows new text while its end is in
    /// view and stays where you scrolled to otherwise, takes a two-hour transcript's update within D-31's 50 ms, and is
    /// editable again after Stop, also when Stop changes no text.
    private static func checkLiveNote(_ main: DemoMode.SampleMain, live: URL, write: (String, URL) -> Void) async {
        let detail = main.notes.detail
        let writing = detail.isBeingWritten
        detail.isBeingWritten = { $0.standardizedFileURL == live.standardizedFileURL }
        defer {
            detail.isBeingWritten = writing
            detail.updateRecording()
        }
        detail.updateRecording()
        await pause(0.4)
        guard let window = main.controller.window, let editor = views(of: NoteTextViewWithCopy.self, in: window.contentView).first,
              let scroll = editor.enclosingScrollView else {
            return fail("main", "live note", "no editor")
        }
        if editor.isEditable || UIProbe.count("notes.recording") == 0 {
            fail("main", "live note", "a recording meeting's note is editable (\(editor.isEditable)) or doesn't say why")
        }
        // A two-hour transcript as `MeetingTranscript.markdown` writes it (turns apart by a blank line, one line break at the
        // end), shown at its end; then the same speaker's next piece joins the last paragraph, and another speaker's follows.
        var turns = ["Meeting, 12 December 2026", ""]
        for minute in 0..<120 {
            for part in 0..<6 {
                turns.append("\(part % 2 == 0 ? "Me" : "Others") (\(minute):\(String(format: "%02d", part * 10))): "
                             + String(repeating: "We go through the numbers of the third quarter together. ", count: 3))
                turns.append("")
            }
        }
        var text = turns.joined(separator: "\n")
        write(text, live)
        main.noteStore.changed(live)
        _ = await waitUntil(timeout: 5) { editor.string.count == text.count }
        editor.scrollRangeToVisible(NSRange(location: (editor.string as NSString).length, length: 0))
        await pause(0.3)
        for (label, ending) in [("same speaker", "The last words.\n"), ("next speaker", "\nMe (120:00): After that.\n")] {
            text = label == "same speaker" ? String(text.dropLast()) + " " + ending : text + ending
            write(text, live)
            main.noteStore.changed(live)
            _ = await waitUntil(timeout: 5) { editor.string == text }
            await pause(0.3)
            if editor.string != text { fail("main", "live note", "\(label): the note didn't grow") }
            if !NoteTextView.Coordinator.showsEnd(editor) {
                fail("main", "live note", "\(label): new text at the end didn't scroll into view")
            }
            if NoteTextView.Coordinator.lastSetMilliseconds > 50 {
                fail("main", "live note", "\(label): a two-hour transcript's update took \(Int(NoteTextView.Coordinator.lastSetMilliseconds)) ms")
            }
        }
        // Scrolled up to read: the view stays.
        editor.scrollRangeToVisible(NSRange(location: 0, length: 0))
        await pause(0.3)
        let top = scroll.contentView.bounds.origin.y
        text += "\nOthers (120:10): And then.\n"
        write(text, live)
        main.noteStore.changed(live)
        _ = await waitUntil(timeout: 5) { editor.string == text }
        await pause(0.3)
        if abs(scroll.contentView.bounds.origin.y - top) > 1 { fail("main", "live note", "the view moved while you read above") }
        // Stop without a new write: editable again, the line gone.
        detail.isBeingWritten = { _ in false }
        UIProbe.reset()
        detail.updateRecording()
        await pause(0.4)
        if !editor.isEditable || UIProbe.count("notes.recording") > 0 {
            fail("main", "live note", "after Stop the note is still read-only (\(!editor.isEditable)) or still says recording")
        }
    }
}
#endif
