// Helper of scripts/test-dictation.sh (#45, D-28): posts the test shortcuts, keeps the clipboard, checks
// what the test needs. The key commands (preflight, hold, toggle) run inside "Murmeli Test Keys.app", which
// `TEST_HOOKS=1 scripts/build-app.sh` builds from this file and signs, launched through LaunchServices so
// macOS asks that app for the Accessibility grant, not whatever runs the checks. The other commands run as a
// plain binary the harness compiles. A command that succeeds prints "ok" (`open` passes no exit status).
//
//   preflight                  fails with what to fix if the screen is locked or keys cannot be posted
//   shortcuts                  fails if the installed Murmeli uses a test shortcut (reads its settings only)
//   hold <seconds>             holds right Control (push-to-talk) for that long
//   toggle                     presses Control-Option-Shift-F19 (hands-free) once
//   talk-paste-last            holds right Control and presses F15 with it: Control-F15 (paste last dictation, #305)
//   note                       presses Control-Option-Shift-F18 (voice note, #85) once
//   translate                  presses Control-Option-Shift-F17 (translate, #65) once
//   escape                     presses Esc once (a key command, run in the key app)
//   pill-click <pid>           clicks the "Stop dictation" pill of that app where Accessibility shows it (#230), after
//                              moving the pointer there; a key command, run in the key app
//   pill-press <pid>           presses that pill as VoiceOver does (#230); a key command, run in the key app
//   frontmost <bundle id>      fails unless that app is in front
//   clipboard-save <folder>    saves every item of the clipboard
//   clipboard-restore <folder> puts the saved items back
//   clipboard-mark <text>      puts a marker text on the clipboard
//   clipboard-wait <text> <s>  waits until the clipboard holds that text again (the restore after a paste)
//   clipboard-has <word>       fails unless the clipboard's text contains that word (ignoring case)
import AppKit
import CoreGraphics

let arguments = Array(CommandLine.arguments.dropFirst())

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

/// The test shortcuts of `TestSession`: right Control, and Control-Option-Shift-F19.
let rightControlKeyCode: CGKeyCode = 62
let rightControlDeviceBit: UInt64 = 0x2000
let f19KeyCode: CGKeyCode = 80
let f18KeyCode: CGKeyCode = 79
let f17KeyCode: CGKeyCode = 64
let f16KeyCode: CGKeyCode = 106
let f15KeyCode: CGKeyCode = 113

func post(_ event: CGEvent?) {
    event?.post(tap: .cghidEventTap)
}

func flagsChanged(down: Bool) -> CGEvent? {
    let event = CGEvent(keyboardEventSource: nil, virtualKey: rightControlKeyCode, keyDown: down)
    event?.type = .flagsChanged
    event?.flags = down ? CGEventFlags(rawValue: CGEventFlags.maskControl.rawValue | rightControlDeviceBit) : []
    return event
}

func installedShortcuts() -> [String: Any] {
    guard let domain = UserDefaults(suiteName: "io.github.nolvane.murmeli") else { return [:] }
    var result: [String: Any] = [:]
    for key in ["shortcut.pushToTalk", "shortcut.toggle", "shortcut.note", "shortcut.translate", "shortcut.pasteLast"] {
        guard let data = domain.data(forKey: key), !data.isEmpty,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
        result[key] = object
    }
    return result
}

switch arguments.first {
case "preflight":
    let session = CGSessionCopyCurrentDictionary() as? [String: Any]
    if session?["CGSSessionScreenIsLocked"] as? Bool == true {
        fail("The screen is locked. Unlock the Mac and run the test again; it types into a window.")
    }
    if !CGPreflightPostEventAccess() {
        fail("Murmeli Test Keys may not send keystrokes. Allow it once in System Settings → Privacy & Security → "
            + "Accessibility (build/test/Murmeli Test Keys.app), then run the test again.")
    }

case "shortcuts":
    let modifiers = (1 << 17) | (1 << 18) | (1 << 19)
    for (key, value) in installedShortcuts() {
        guard let shortcut = value as? [String: Any], let keyCode = shortcut["keyCode"] as? Int else { continue }
        let kind = shortcut["kind"] as? String
        let flags = shortcut["modifiers"] as? Int ?? 0
        if (kind == "modifierKey" && keyCode == Int(rightControlKeyCode))
            || (kind == "keyCombo" && [Int(f19KeyCode), Int(f18KeyCode), Int(f17KeyCode), Int(f16KeyCode)].contains(keyCode) && flags == modifiers)
            || (kind == "keyCombo" && keyCode == Int(f15KeyCode) && flags == 1 << 18) {
            fail("The installed Murmeli uses a test shortcut (\(key)): it would dictate too. Change it in its settings.")
        }
    }

case "hold":
    guard arguments.count > 1, let seconds = Double(arguments[1]) else { fail("usage: hold <seconds>") }
    post(flagsChanged(down: true))
    Thread.sleep(forTimeInterval: seconds)
    post(flagsChanged(down: false))

case "talk-paste-last":
    // Push to talk's own key as the combination's modifier (#305): macOS hands Murmeli the combination, not the F15 press.
    post(flagsChanged(down: true))
    Thread.sleep(forTimeInterval: 0.3)
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: f15KeyCode, keyDown: down)
        event?.flags = CGEventFlags(rawValue: CGEventFlags.maskControl.rawValue | rightControlDeviceBit
            | CGEventFlags.maskSecondaryFn.rawValue)
        post(event)
        Thread.sleep(forTimeInterval: 0.05)
    }
    Thread.sleep(forTimeInterval: 0.3)
    post(flagsChanged(down: false))

case "press":
    // Right Control down and never up: a release a screen lock swallowed (#98). The cleanup's "hold 0" lets go.
    post(flagsChanged(down: true))

case "toggle", "note", "translate", "read-aloud":
    let functionKey = ["note": f18KeyCode, "translate": f17KeyCode, "read-aloud": f16KeyCode][arguments[0]] ?? f19KeyCode
    // As a keyboard sends it: left Control, Option and Shift go down one after another, F19 is pressed with
    // all three held, then they come up. Left keys, so the right Control of push-to-talk is never touched.
    let modifiers: [(key: CGKeyCode, flag: CGEventFlags, deviceBit: UInt64)] = [
        (59, .maskControl, 0x0001), (58, .maskAlternate, 0x0020), (56, .maskShift, 0x0002),
    ]
    var flags: UInt64 = 0
    func modifier(_ key: CGKeyCode) {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true)
        event?.type = .flagsChanged
        event?.flags = CGEventFlags(rawValue: flags)
        post(event)
        Thread.sleep(forTimeInterval: 0.03)
    }
    for entry in modifiers {
        flags |= entry.flag.rawValue | entry.deviceBit
        modifier(entry.key)
    }
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: functionKey, keyDown: down)
        // A keyboard marks its function keys with the fn flag; without it macOS matches no hot key.
        event?.flags = CGEventFlags(rawValue: flags | CGEventFlags.maskSecondaryFn.rawValue)
        post(event)
        Thread.sleep(forTimeInterval: 0.05)
    }
    for entry in modifiers.reversed() {
        flags &= ~(entry.flag.rawValue | entry.deviceBit)
        modifier(entry.key)
    }

case "escape":
    for down in [true, false] {
        post(CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down))
        Thread.sleep(forTimeInterval: 0.05)
    }

case "pill-click", "pill-press":
    // The pill as an assistive app sees it, found by its name, not by where Murmeli says it is: a click there proves
    // that the pill takes a real click where it is drawn (#230).
    guard arguments.count > 1, let pid = pid_t(arguments[1]) else { fail("usage: \(arguments[0]) <pid>") }
    let app = AXUIElementCreateApplication(pid)
    func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
    func find(_ element: AXUIElement, depth: Int) -> AXUIElement? {
        for name in [kAXDescriptionAttribute, kAXTitleAttribute] where attribute(element, name) as? String == "Stop dictation" {
            return element
        }
        guard depth < 12, let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        for child in children { if let found = find(child, depth: depth + 1) { return found } }
        return nil
    }
    var pill: AXUIElement?
    let deadline = Date().addingTimeInterval(3)
    while pill == nil, Date() < deadline {
        pill = find(app, depth: 0)
        if pill == nil { Thread.sleep(forTimeInterval: 0.1) }
    }
    guard let pill else { fail("no \"Stop dictation\" pill in the app's Accessibility within 3 s") }
    if arguments[0] == "pill-press" {
        let result = AXUIElementPerformAction(pill, kAXPressAction as CFString)
        if result != .success { fail("pressing the pill failed: \(result.rawValue)") }
    } else {
        var origin = CGPoint.zero, size = CGSize.zero
        guard let position = attribute(pill, kAXPositionAttribute), let extent = attribute(pill, kAXSizeAttribute),
              AXValueGetValue(position as! AXValue, .cgPoint, &origin), AXValueGetValue(extent as! AXValue, .cgSize, &size),
              size.width > 0 else { fail("the pill has no frame in Accessibility") }
        // Accessibility counts from the top left of the main display, as mouse events do.
        let center = CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
        post(CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: center, mouseButton: .left))
        // Murmeli looks for the pointer 30 times a second; let it see it on the pill first, as a person clicks what they see
        // under the pointer. macOS then names the pill's window as the one a click would reach.
        _ = NSApplication.shared // Without the window server's connection every point has window 0.
        func owner() -> pid_t? {
            guard let main = NSScreen.screens.first else { return nil }
            let number = NSWindow.windowNumber(at: NSPoint(x: center.x, y: main.frame.maxY - center.y), belowWindowWithWindowNumber: 0)
            let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(max(0, number))) as? [[String: Any]]
            return (info?.first?[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
        }
        Thread.sleep(forTimeInterval: 0.15)
        let ready = Date().addingTimeInterval(2)
        while owner() != pid, Date() < ready { Thread.sleep(forTimeInterval: 0.05) }
        let pointer = CGEvent(source: nil)?.location ?? .zero
        if hypot(pointer.x - center.x, pointer.y - center.y) > 2 { fail("the pointer was moved away from the pill during the test (someone at the Mac?)") }
        if owner() != pid { fail("the pill does not take the mouse 2 s after the pointer came to it") }
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            post(CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: center, mouseButton: .left))
            Thread.sleep(forTimeInterval: 0.05)
        }
    }

case "frontmost":
    guard arguments.count > 1 else { fail("usage: frontmost <bundle id>") }
    let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
    if front != arguments[1] { fail("\(front) is in front instead of the test's text field.") }

case "clipboard-save":
    guard arguments.count > 1 else { fail("usage: clipboard-save <folder>") }
    let folder = URL(fileURLWithPath: arguments[1], isDirectory: true)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var items: [[String: String]] = []
    for (index, item) in (NSPasteboard.general.pasteboardItems ?? []).enumerated() {
        var types: [String: String] = [:]
        for (typeIndex, type) in item.types.enumerated() {
            guard let data = item.data(forType: type) else { continue }
            let name = "item\(index)-\(typeIndex).data"
            try? data.write(to: folder.appendingPathComponent(name))
            types[type.rawValue] = name
        }
        items.append(types)
    }
    let index = try? JSONSerialization.data(withJSONObject: items)
    try? index?.write(to: folder.appendingPathComponent("clipboard.json"))

case "clipboard-restore":
    guard arguments.count > 1 else { fail("usage: clipboard-restore <folder>") }
    let folder = URL(fileURLWithPath: arguments[1], isDirectory: true)
    guard let data = try? Data(contentsOf: folder.appendingPathComponent("clipboard.json")),
          let items = try? JSONSerialization.jsonObject(with: data) as? [[String: String]] else { exit(0) }
    let restored = items.map { types -> NSPasteboardItem in
        let item = NSPasteboardItem()
        for (type, name) in types {
            if let data = try? Data(contentsOf: folder.appendingPathComponent(name)) {
                item.setData(data, forType: NSPasteboard.PasteboardType(type))
            }
        }
        return item
    }
    NSPasteboard.general.clearContents()
    if !restored.isEmpty { NSPasteboard.general.writeObjects(restored) }

case "clipboard-mark":
    guard arguments.count > 1 else { fail("usage: clipboard-mark <text>") }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(arguments[1], forType: .string)

case "clipboard-wait":
    guard arguments.count > 2, let seconds = Double(arguments[2]) else { fail("usage: clipboard-wait <text> <seconds>") }
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        if NSPasteboard.general.string(forType: .string) == arguments[1] { exit(0) }
        Thread.sleep(forTimeInterval: 0.1)
    }
    fail("The clipboard was not put back after the paste within \(Int(seconds)) s.")

case "clipboard-has":
    guard arguments.count > 1 else { fail("usage: clipboard-has <word>") }
    let text = NSPasteboard.general.string(forType: .string)?.lowercased() ?? ""
    if !text.contains(arguments[1].lowercased()) { fail("The clipboard does not hold \"\(arguments[1])\".") }

default:
    fail("usage: test-dictation-helper preflight|shortcuts|hold|toggle|clipboard-save|clipboard-restore|clipboard-mark|clipboard-wait")
}

// Only the key app reports this way; the plain binary answers with its exit status.
if Bundle.main.bundleIdentifier != nil { print("ok") }
