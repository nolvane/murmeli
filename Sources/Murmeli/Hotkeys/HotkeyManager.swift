import AppKit
import Carbon
import MurmeliKit

/// Global shortcuts.
///
/// - Key combos (⌥⇧Space) go through Carbon `RegisterEventHotKey`: no permission needed, the key
///   press is swallowed so it never types into the front app, and press and release both arrive.
/// - Single modifier keys (right ⌥, fn) can't be registered that way. They are watched with
///   `NSEvent` monitors, which need Accessibility access.
@MainActor
final class HotkeyManager: ObservableObject {

    enum Role: Hashable {
        case pushToTalk
        case toggle
    }

    enum Action {
        case pushToTalkDown
        case pushToTalkUp
        /// The hold turned out to be part of another shortcut (e.g. ⌥G for @).
        case pushToTalkCancelled
        case toggle
        case cancel
    }

    var onAction: ((Action) -> Void)?

    /// Shortcuts that another app already owns.
    @Published private(set) var unavailable: Set<Role> = []

    /// Set while the settings window records a new shortcut. Combos are released meanwhile,
    /// so pressing the current shortcut reaches the recorder instead of starting a dictation.
    var isPaused = false {
        didSet {
            guard isPaused != oldValue else { return }
            applyRegistrations()
        }
    }

    private var pushToTalk: Shortcut?
    private var toggle: Shortcut?

    private enum HotKeyID: UInt32 {
        case pushToTalk = 1
        case toggle = 2
        case escape = 3
    }

    private static let signature: OSType = 0x4D52_4D4C // "MRML"
    private var handlerRef: EventHandlerRef?
    private var hotKeyRefs: [HotKeyID: EventHotKeyRef] = [:]
    private var comboPushToTalkDown = false

    private struct Hold {
        var isDown = false
        var since = Date.distantPast
        var interrupted = false
    }

    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var pushToTalkHold = Hold()
    private var toggleHold = Hold()

    /// A hold of the push-to-talk modifier counts as "typing a shortcut" only this long;
    /// later key presses don't stop the dictation.
    private let interruptWindow: TimeInterval = 1.0
    /// A tap of a modifier-only toggle must be shorter than this.
    private let tapThreshold: TimeInterval = 0.5

    init() {
        installCarbonHandler()
    }

    func configure(pushToTalk: Shortcut?, toggle: Shortcut?) {
        self.pushToTalk = pushToTalk
        self.toggle = toggle
        applyRegistrations()
        reinstallMonitors()
    }

    private func applyRegistrations() {
        pushToTalkHold = Hold()
        toggleHold = Hold()
        comboPushToTalkDown = false
        unregister(.pushToTalk)
        unregister(.toggle)
        guard !isPaused else { return }

        var failed: Set<Role> = []
        if let pushToTalk, pushToTalk.kind == .keyCombo, !register(pushToTalk, as: .pushToTalk) {
            failed.insert(.pushToTalk)
        }
        if let toggle, toggle.kind == .keyCombo, !register(toggle, as: .toggle) {
            failed.insert(.toggle)
        }
        if failed != unavailable { unavailable = failed }
    }

    /// Escape cancels a dictation; it is only claimed while recording.
    func setEscapeActive(_ active: Bool) {
        unregister(.escape)
        if active {
            _ = register(Shortcut.combo(keyCode: UInt16(kVK_Escape), modifiers: []), as: .escape)
        }
    }

    /// Re-adds the event monitors, e.g. after Accessibility access was granted.
    func reinstallMonitors() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil

        guard pushToTalk?.kind == .modifierKey || toggle?.kind == .modifierKey else { return }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event
        }
    }

    // MARK: - Carbon

    private func installCarbonHandler() {
        var types = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        let context = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard status == noErr else { return status }
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            let manager = Unmanaged<HotkeyManager>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { manager.handleHotKey(hotKeyID.id, pressed: pressed) }
            return noErr
        }, types.count, &types, context, &handlerRef)
        if status != noErr { Log.hotkeys.error("Could not install hot key handler: \(status)") }
    }

    private func register(_ shortcut: Shortcut, as id: HotKeyID) -> Bool {
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode), Self.carbonModifiers(shortcut.modifiers),
            EventHotKeyID(signature: Self.signature, id: id.rawValue),
            GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else {
            Log.hotkeys.error("Shortcut \(id.rawValue) unavailable: \(status)")
            return false
        }
        hotKeyRefs[id] = ref
        return true
    }

    private func unregister(_ id: HotKeyID) {
        if let ref = hotKeyRefs.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
    }

    private func handleHotKey(_ rawID: UInt32, pressed: Bool) {
        guard !isPaused, let id = HotKeyID(rawValue: rawID) else { return }
        switch id {
        case .pushToTalk:
            if pressed, !comboPushToTalkDown {
                comboPushToTalkDown = true
                onAction?(.pushToTalkDown)
            } else if !pressed, comboPushToTalkDown {
                comboPushToTalkDown = false
                onAction?(.pushToTalkUp)
            }
        case .toggle:
            if pressed { onAction?(.toggle) }
        case .escape:
            if pressed { onAction?(.cancel) }
        }
    }

    private static func carbonModifiers(_ modifiers: Shortcut.Modifiers) -> UInt32 {
        var result: UInt32 = 0
        if modifiers.contains(.command) { result |= UInt32(cmdKey) }
        if modifiers.contains(.shift) { result |= UInt32(shiftKey) }
        if modifiers.contains(.option) { result |= UInt32(optionKey) }
        if modifiers.contains(.control) { result |= UInt32(controlKey) }
        return result
    }

    // MARK: - Modifier-only keys

    private func handle(_ event: NSEvent) {
        guard !isPaused else { return }
        // Work on copies and emit actions only after the state is stored back,
        // so an action handler can never observe or overlap a half-updated hold.
        var actions: [Action] = []
        switch event.type {
        case .flagsChanged:
            let raw = UInt(event.modifierFlags.rawValue)
            if let key = pushToTalk?.modifierKey {
                pushToTalkHold = update(pushToTalkHold, key: key, keyCode: event.keyCode, raw: raw,
                                        role: .pushToTalk, actions: &actions)
            }
            if let key = toggle?.modifierKey {
                toggleHold = update(toggleHold, key: key, keyCode: event.keyCode, raw: raw,
                                    role: .toggle, actions: &actions)
            }
        case .keyDown:
            pushToTalkHold = interrupt(pushToTalkHold, role: .pushToTalk, actions: &actions)
            toggleHold = interrupt(toggleHold, role: .toggle, actions: &actions)
        default:
            break
        }
        actions.forEach { onAction?($0) }
    }

    private func update(_ current: Hold, key: ModifierKey, keyCode: UInt16, raw: UInt, role: Role,
                        actions: inout [Action]) -> Hold {
        var hold = current
        let isDown = key.isDown(inRawFlags: raw)

        guard keyCode == key.rawValue else {
            // Another modifier joined in: this is a regular shortcut such as ⌥⌘X.
            return interrupt(hold, role: role, actions: &actions)
        }

        if isDown, !hold.isDown {
            guard key.otherModifiers(inRawFlags: raw).isEmpty else { return hold }
            hold = Hold(isDown: true, since: Date(), interrupted: false)
            if role == .pushToTalk { actions.append(.pushToTalkDown) }
        } else if !isDown, hold.isDown {
            let duration = Date().timeIntervalSince(hold.since)
            hold.isDown = false
            switch role {
            case .pushToTalk:
                if !hold.interrupted { actions.append(.pushToTalkUp) }
            case .toggle:
                if !hold.interrupted, duration < tapThreshold { actions.append(.toggle) }
            }
        }
        return hold
    }

    private func interrupt(_ current: Hold, role: Role, actions: inout [Action]) -> Hold {
        var hold = current
        guard hold.isDown, !hold.interrupted else { return hold }
        if role == .pushToTalk {
            guard Date().timeIntervalSince(hold.since) < interruptWindow else { return hold }
            actions.append(.pushToTalkCancelled)
        }
        hold.interrupted = true
        return hold
    }
}
