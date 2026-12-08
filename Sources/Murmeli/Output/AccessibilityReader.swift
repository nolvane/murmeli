import AppKit
import ApplicationServices
import Foundation
import MurmeliKit
import os

/// Reads other apps through the Accessibility API. Not tied to the main thread: Accessibility calls
/// block until the other app answers, so the screen walk for #37 runs on a background thread.
enum AccessibilityReader {

    /// Electron apps already asked to build their accessibility tree, by process.
    private static let requested = OSAllocatedUnfairLock(initialState: Set<pid_t>())

    /// The element with the keyboard focus, if the front app tells.
    static func focusedElement(timeout: Float = 0.1) -> AXUIElement? {
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, timeout)
        guard let element = element(systemWide, kAXFocusedUIElementAttribute) else { return nil }
        AXUIElementSetMessagingTimeout(element, timeout)
        return element
    }

    /// Asks an app once to expose its text to Accessibility, as Electron apps (Slack, the Claude app,
    /// VS Code) only do when asked (`AXManualAccessibility`); other apps ignore it. `true` if it was
    /// asked now and said yes.
    static func requestAccessibilityOnce(of processID: pid_t) -> Bool {
        guard requested.withLock({ $0.insert(processID).inserted }) else { return false }
        let app = AXUIElementCreateApplication(processID)
        AXUIElementSetMessagingTimeout(app, 0.1)
        return AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue) == .success
    }

    /// Whether a secure text field (a password) has the keyboard focus (#38: nothing is rewritten then).
    /// `true` without Accessibility, when nothing can be read. A focus an app doesn't report counts as not
    /// secure: macOS's own password fields, which browsers use too, always report themselves, while many
    /// apps (Electron) report no focus at all. Blocks; call it off the main thread.
    static func secureFieldHasFocus() -> Bool {
        guard AXIsProcessTrusted() else { return true }
        guard let focused = focusedElement() else { return false }
        return isSecure(focused)
    }

    // MARK: - Website rules (#79, D-40)

    /// The host of the page whose text field has the focus, `nil` when it can't be told (focus in the
    /// address bar, a browser that exposes nothing). Walks up to the outermost web area, so a field inside an
    /// embedded frame counts for the page you see. Only the host leaves this function; the address is never
    /// kept or logged. Blocks; call it off the main thread.
    static func focusedPageHost() -> String? {
        guard AXIsProcessTrusted() else { return nil }
        // Chromium without a screen reader reports no focus; its address bar still tells the page (D-40).
        guard var element = focusedElement() else { return addressBarHost() }
        var outermost: AXUIElement?
        // A hung browser stops the walk: at most half a second, then what was found counts.
        let deadline = Date().addingTimeInterval(0.5)
        for _ in 0..<80 where Date() < deadline {
            if string(element, kAXRoleAttribute) == "AXWebArea" { outermost = element }
            guard let parent = self.element(element, kAXParentAttribute) else { break }
            AXUIElementSetMessagingTimeout(parent, 0.1)
            element = parent
        }
        guard let outermost else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(outermost, "AXURL" as CFString, &value) == .success,
              let value, CFGetTypeID(value) == CFURLGetTypeID()
        else { return nil }
        return WebsiteTemplates.host(fromURL: (value as! CFURL) as URL)
    }

    /// The host in the address bar of the front window of the front app (Chromium, D-40). Only the host
    /// leaves this function. Searches the window's controls breadth first, at most 400 elements and 0.3 s.
    private static func addressBarHost() -> String? {
        guard let processID = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        let app = AXUIElementCreateApplication(processID)
        AXUIElementSetMessagingTimeout(app, 0.1)
        guard let window = element(app, kAXFocusedWindowAttribute) else { return nil }
        let deadline = Date().addingTimeInterval(0.3)
        var queue = [window]
        var head = 0
        while head < queue.count, head < 400, Date() < deadline {
            let current = queue[head]
            head += 1
            AXUIElementSetMessagingTimeout(current, 0.05)
            if AddressBar.isAddressBar(role: string(current, kAXRoleAttribute),
                                       keyShortcuts: string(current, "AXKeyShortcutsValue")) {
                var focused: CFTypeRef?
                AXUIElementCopyAttributeValue(current, kAXFocusedAttribute as CFString, &focused)
                return AddressBar.host(value: string(current, kAXValueAttribute),
                                       focused: (focused as? Bool) ?? true)
            }
            var children: CFTypeRef?
            if AXUIElementCopyAttributeValue(current, kAXChildrenAttribute as CFString, &children) == .success,
               let children = children as? [AXUIElement] {
                queue.append(contentsOf: children.prefix(400 - queue.count))
            }
        }
        return nil
    }

    /// Apps macOS opens web links with: where website rules apply (D-40). Asks Launch Services, so call it
    /// off the main thread.
    static func browserBundleIDs() -> Set<String> {
        guard let web = URL(string: "https://example.com") else { return [] }
        return Set(NSWorkspace.shared.urlsForApplications(toOpen: web).compactMap { Bundle(url: $0)?.bundleIdentifier })
    }

    // MARK: - Screen text (#37)

    struct Limits: Sendable {
        /// A slow app or a huge page stops the walk at the next element (each element can add up to two
        /// timeouts), see D-27.
        var seconds = 0.3
        var elements = 1500
        var characters = 100_000
        var timeoutPerElement: Float = 0.05
    }

    struct ScreenText: Sendable {
        var text: String
        var elements: Int
        var seconds: Double
    }

    /// The text of the focused window of an app: values, titles and descriptions, never what is in or
    /// below a secure text field, and nothing at all while a secure field has the focus. `nil` when there
    /// is nothing to read. Blocks; call it off the main thread.
    static func screenText(processID: pid_t, limits: Limits = Limits()) -> ScreenText? {
        let app = AXUIElementCreateApplication(processID)
        AXUIElementSetMessagingTimeout(app, limits.timeoutPerElement * 2)
        if let focused = element(app, kAXFocusedUIElementAttribute), isSecure(focused) { return nil }
        guard let window = element(app, kAXFocusedWindowAttribute) else { return nil }
        return screenText(window: window, limits: limits)
    }

    /// The text of one window, walked breadth-first within the limits.
    static func screenText(window: AXUIElement, limits: Limits = Limits()) -> ScreenText {
        let started = Date()
        let attributes = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute,
                          kAXChildrenAttribute] as CFArray
        var queue: [AXUIElement] = [window]
        var head = 0
        var parts: [String] = []
        var characters = 0

        func add(_ string: String?) {
            guard let string, !string.isEmpty, characters < limits.characters else { return }
            let part = String(string.prefix(limits.characters - characters))
            characters += part.count
            parts.append(part)
        }

        while head < queue.count, head < limits.elements, characters < limits.characters,
              Date().timeIntervalSince(started) < limits.seconds {
            let element = queue[head]
            head += 1
            AXUIElementSetMessagingTimeout(element, limits.timeoutPerElement)
            var values: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(element, attributes, [], &values) == .success,
                  let list = values as? [AnyObject], list.count == 5
            else { continue }
            let role = list[0] as? String
            let subrole = list[1] as? String
            // A secure field and everything inside it stay unread, its value is never asked for.
            guard !ScreenTextPolicy.isSecure(role: role, subrole: subrole) else { continue }
            add(list[2] as? String)
            add(list[3] as? String)
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value) == .success {
                add(value as? String)
            }
            // No more than can be visited: a huge list or table would otherwise queue every row.
            if let children = list[4] as? [AXUIElement], queue.count < limits.elements {
                queue.append(contentsOf: children.prefix(limits.elements - queue.count))
            }
        }
        return ScreenText(text: parts.joined(separator: "\n"), elements: head,
                          seconds: Date().timeIntervalSince(started))
    }

    private static func isSecure(_ element: AXUIElement) -> Bool {
        ScreenTextPolicy.isSecure(role: string(element, kAXRoleAttribute), subrole: string(element, kAXSubroleAttribute))
    }

    private static func element(_ parent: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(parent, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return (value as! AXUIElement)
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }
}
