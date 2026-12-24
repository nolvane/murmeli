#if MURMELI_TOOLS
import AppKit
import MurmeliKit
import SwiftUI

/// `Murmeli readme-pictures <folder> [light|dark] -AppleLanguages "(en)" -AppleLocale en_US`
///
/// Draws the README's pictures with made-up English content, never on the screen and never from your own notes, history
/// or dictionary (D-157). Run it for each release and copy the pictures into `docs/`.
@MainActor
enum ReadmePictures {
    static func run(_ arguments: [String]) -> Int32 {
        guard arguments.count >= 2 else {
            FileHandle.standardError.write(Data("Usage: Murmeli readme-pictures <folder> [light|dark]\n".utf8))
            return 2
        }
        // A home folder of its own, so the notes' place reads "~/Documents/Murmeli/Notes" and nothing real is touched.
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-readme-\(UUID().uuidString)", isDirectory: true)
        setenv("CFFIXED_USER_HOME", home.path, 1)
        guard NSHomeDirectory() == home.path else {
            FileHandle.standardError.write(Data("The home folder could not be replaced\n".utf8))
            return 1
        }
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = URL(fileURLWithPath: arguments[1], isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        NSApp.appearance = NSAppearance(named: arguments.dropFirst(2).contains("dark") ? .darkAqua : .aqua)

        pill(.bottom, size: NSSize(width: 640, height: 180), to: folder.appendingPathComponent("overlay.png"))
        pill(.right, size: OverlayController.panelSize, to: folder.appendingPathComponent("overlay-right.png"))

        let now = Date()
        let notesFolder = home.appendingPathComponent("Documents/Murmeli/Notes", isDirectory: true)
        let notes = files(now: now)
        let pages: [(name: String, section: MainSection, opensFirst: Bool)] = [
            ("main-history", .history, false), ("main-notes", .notes, true),
            ("main-meetings", .meetings, true), ("main-dictionary", .dictionary, false),
            ("main-statistics", .statistics, false),
        ]
        for page in pages {
            let defaults = ThrowawayDefaults.make(prefix: "murmeli.readme")
            let history = HistoryStore(retention: .week, directory: nil)
            history.showForPreview(dictations(now: now))
            let sample = DemoMode.sampleMainWindow(
                settings: AppSettings(defaults: defaults), defaults: defaults, history: history, section: page.section,
                notesFolder: notesFolder, writeNotes: { folder in
                    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    for (name, text) in notes { try? Data(text.utf8).write(to: folder.appendingPathComponent(name)) }
                }, dictionary: dictionary, corrected: "Kathryn")
            sample.controller.show(activating: false)
            sample.controller.window?.alphaValue = 0
            RunLoop.main.run(until: Date().addingTimeInterval(1))
            if page.opensFirst, let table = PreviewRenderer.table(in: sample.controller.window?.contentView) {
                // The newest one, as a click on its row.
                table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
                RunLoop.main.run(until: Date().addingTimeInterval(1))
            }
            if let frame = sample.controller.window?.contentView?.superview {
                PreviewRenderer.draw(frame, to: folder.appendingPathComponent("\(page.name).png"))
            }
            sample.controller.close()
        }
        print("Wrote the README's pictures to \(folder.path)")
        return 0
    }

    private static func pill(_ place: PillPlace, size: NSSize, to url: URL) {
        let model = OverlayModel()
        for step in 0..<40 { model.meter.push(Float(0.55 + 0.4 * sin(Double(step) * 0.8))) }
        model.place = place
        model.phase = .listening
        model.previewText = "Can we move the meeting to tomorrow at 3 pm?"
        PreviewRenderer.render(OverlayView(model: model).background(StageBackdrop.gradient), size: size, to: url)
    }

    private static let dictionary = """
    Kubernetes
    Lake Zurich
    Kathryn
    Swift Package Manager
    Murmeli
    mac book -> MacBook
    my email => name@example.com

    """

    private static func dictations(now: Date) -> DictationHistory {
        let entries: [(minutes: Double, text: String, app: String, id: String)] = [
            (4, "Thanks for the documents. I'll look through them by Friday and get back to you.", "Mail", "com.apple.mail"),
            (26, "Bread, milk, apples and coffee", "Notes", "com.apple.Notes"),
            (51, "Can we move the meeting to 3 pm? I have another appointment before that.", "Messages", "com.apple.MobileSMS"),
            (1_500, "Please test the new version on all devices once more before the release.", "Messages", "com.apple.MobileSMS"),
            (1_560, "Quick update: the quote for the new windows arrived yesterday. It is slightly over budget, but it includes "
                + "installation and disposal. Let's look at it together next week and then decide.", "Mail", "com.apple.mail"),
            (1_640, "Book a table for six on Saturday at 7 pm", "Notes", "com.apple.Notes"),
        ]
        return DictationHistory(entries: entries.map {
            .init(date: now.addingTimeInterval(-$0.minutes * 60), text: $0.text, appName: $0.app, appBundleID: $0.id)
        })
    }

    /// Notes and meetings of the last days, named and written as the app does.
    private static func files(now: Date) -> [(String, String)] {
        func stamp(_ days: Int, _ time: String) -> String {
            let day = Calendar.current.date(byAdding: .day, value: -days, to: now) ?? now
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            return "\(formatter.string(from: day)) \(time)"
        }
        return [
            ("\(stamp(1, "18.40")) Ideas for the team dinner.md", """
            Ideas for the team dinner

            We meet on **Friday** at 7 pm. Ask *Anna* about the reservation.

            - Fondue or raclette
            - A vegetarian option
            - Bread from the bakery

            Please confirm by Wednesday.

            """),
            ("\(stamp(2, "07.55")) Call the garage.md", "Call the garage\n\nAbout the winter tires and the brakes.\n"),
            ("\(stamp(4, "12.10")) Groceries for Saturday.md", "Groceries for Saturday\n\nBread, milk, apples and coffee.\n"),
            ("\(stamp(7, "21.03")) Book tip from Anna.md", "Book tip from Anna\n\nThe one about the lighthouse, for the holidays.\n"),
            ("\(stamp(1, "09.00")) Meeting FaceTime.md", """
            Meeting in FaceTime

            Me (0:00): Good morning. Shall we start with the budget?

            Anna (0:06): Yes, please. The numbers for the third quarter are in.

            Ben (0:14): They look good. Only travel is higher than planned.

            Me (0:21): Fine, then let's go through them by Friday.

            Anna (0:27): I'll send the table to both of you today.

            """),
            ("\(stamp(6, "14.30")) Meeting.md", "Meeting about the move\n\nMe (0:00): The boxes arrive on Monday.\n\nAnna (0:09): I can help from eight.\n"),
        ]
    }
}
#endif
