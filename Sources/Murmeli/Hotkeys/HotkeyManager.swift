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

    /// In the order Settings → Dictation shows them; a new case gets its row and the duplicate check by itself (D-113).
    enum Role: Hashable, CaseIterable {
        case pushToTalk
        case toggle
        /// Pastes the last dictation again (#76).
        case pasteLast
        /// Starts and saves a voice note (#85).
        case note
        /// Starts a dictation that is translated, and pastes it (#65, D-52).
        case translate
        /// Reads the selected text aloud, or stops reading (#132, D-72).
        case readAloud
    }

    enum Action {
        case pushToTalkDown
        case pushToTalkUp
        /// The hold turned out to be part of another shortcut (e.g. ⌥G for @).
        case pushToTalkCancelled
        /// The translate key joined the hold (D-160).
        case pushToTalkTranslate
        case toggle
        case cancel
        case pasteLast
        case note
        case translate
        case readAloud
    }

    /// The holds were forgotten: after a wake, an unlock or other shortcuts.
    var onReset: (() -> Void)?
    var onAction: ((Action) -> Void)?

    /// Shortcuts that another app already owns.
    @Published private(set) var unavailable: Set<Role> = []

    /// The shortcut a field of Settings records now, at most one (#224): starting another field ends this one's recording.
    @Published var recording: Role? {
        didSet {
            guard (recording == nil) != (oldValue == nil) else { return }
            applyRegistrations()
        }
    }

    /// True while a field records a new shortcut. Combos are released meanwhile, so pressing the current shortcut reaches the
    /// recorder instead of starting a dictation; they come back only when no field records (#224).
    var isPaused: Bool { recording != nil }

    private var pushToTalk: Shortcut?
    private var toggle: Shortcut?
    private var pasteLast: Shortcut?
    private var note: Shortcut?
    private var translate: Shortcut?
    private var readAloud: Shortcut?
    /// Held with a single-key push-to-talk, it makes that dictation a translation (D-160).
    private var translateKey: ModifierKey?

    enum HotKeyID: UInt32 {
        case pushToTalk = 1
        case toggle = 2
        case escape = 3
        case pasteLast = 4
        case note = 5
        case translate = 6
        case readAloud = 7
    }

    private let registers: Bool
    /// Esc is claimed now, for `demo check`.
    private(set) var claimsEscape = false
    private var leavingObservers: [NSObjectProtocol] = []

    private static let signature: OSType = 0x4D52_4D4C // "MRML"
    private var handlerRef: EventHandlerRef?
    private var hotKeyRefs: [HotKeyID: EventHotKeyRef] = [:]
    private var comboPushToTalkDown = false

    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var pushToTalkHold = ModifierHoldTracker(role: .pushToTalk)
    private var toggleHold = ModifierHoldTracker(role: .toggle)
    /// A tap of a single modifier key, as for hands-free; its taps paste instead of toggling (#76).
    private var pasteLastHold = ModifierHoldTracker(role: .toggle)
    /// A tap of a single modifier key starts or saves a voice note (#85).
    private var noteHold = ModifierHoldTracker(role: .toggle)
    /// A tap of a single modifier key starts or ends a translated dictation (#65).
    private var translateHold = ModifierHoldTracker(role: .toggle)
    /// A tap of a single modifier key starts or stops reading aloud (#132).
    private var readAloudHold = ModifierHoldTracker(role: .toggle)
    private var wakeObservers: [NSObjectProtocol] = []

    /// `registers: false` for `demo check`: no key of yours is ever claimed.
    init(registers: Bool = true) {
        self.registers = registers
        guard registers else { return }
        installCarbonHandler()
        observeWake()
        observeLeaving()
    }

    /// A field stops waiting for a shortcut when you go to another app or its window closes: the field would never hear the
    /// keys there, while every shortcut stayed off (#286, D-145).
    private func observeLeaving() {
        let center = NotificationCenter.default
        let end: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.recording != nil else { return }
                self.recording = nil
            }
        }
        leavingObservers = [
            center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main, using: end),
            center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
                // Not a tooltip's or menu's panel: only a window that can hold the field.
                if (note.object as? NSWindow)?.styleMask.contains(.titled) == true { end(note) }
            },
        ]
    }

    /// A release that happened while the Mac slept or the screen was locked never reaches the monitors.
    /// Forget the holds then, so the first press afterwards starts a dictation (#11).
    private func observeWake() {
        let reset: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.resetHolds() }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        wakeObservers = [
            workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: reset),
            workspace.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main,
                                  using: reset),
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main, using: reset),
        ]
    }

    /// After a wake or an unlock. Also called by `demo check`.
    func resetHolds() {
        pushToTalkHold.reset()
        toggleHold.reset()
        pasteLastHold.reset()
        noteHold.reset()
        translateHold.reset()
        readAloudHold.reset()
        // A combination's release is lost to a lock as well (#283).
        comboPushToTalkDown = false
        onReset?()
    }

    func configure(pushToTalk: Shortcut?, toggle: Shortcut?, pasteLast: Shortcut? = nil, note: Shortcut? = nil,
                   translate: Shortcut? = nil, readAloud: Shortcut? = nil, translateKey: ModifierKey? = nil) {
        self.translateKey = translateKey
        self.pushToTalk = pushToTalk
        self.toggle = toggle
        self.pasteLast = pasteLast
        self.note = note
        self.translate = translate
        self.readAloud = readAloud
        applyRegistrations()
        reinstallMonitors()
    }

    private func applyRegistrations() {
        resetHolds()
        unregister(.pushToTalk)
        unregister(.toggle)
        unregister(.pasteLast)
        unregister(.note)
        unregister(.translate)
        unregister(.readAloud)
        guard !isPaused else { return }

        var failed: Set<Role> = []
        if let pushToTalk, pushToTalk.kind == .keyCombo, !register(pushToTalk, as: .pushToTalk) {
            failed.insert(.pushToTalk)
        }
        if let toggle, toggle.kind == .keyCombo, !register(toggle, as: .toggle) {
            failed.insert(.toggle)
        }
        if let pasteLast, pasteLast.kind == .keyCombo, !register(pasteLast, as: .pasteLast) {
            failed.insert(.pasteLast)
        }
        if let note, note.kind == .keyCombo, !register(note, as: .note) {
            failed.insert(.note)
        }
        if let translate, translate.kind == .keyCombo, !register(translate, as: .translate) {
            failed.insert(.translate)
        }
        if let readAloud, readAloud.kind == .keyCombo, !register(readAloud, as: .readAloud) {
            failed.insert(.readAloud)
        }
        if failed != unavailable { unavailable = failed }
    }

    /// Escape cancels a dictation; it is only claimed while recording.
    func setEscapeActive(_ active: Bool) {
        claimsEscape = active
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

        guard registers else { return }
        guard [pushToTalk, toggle, pasteLast, note, translate, readAloud].contains(where: { $0?.kind == .modifierKey }) else { return }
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
            let time = GetEventTime(event)
            let manager = Unmanaged<HotkeyManager>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { manager.handleHotKey(hotKeyID.id, pressed: pressed, at: time) }
            return noErr
        }, types.count, &types, context, &handlerRef)
        if status != noErr { Log.hotkeys.error("Could not install hot key handler: \(status)") }
    }

    private func register(_ shortcut: Shortcut, as id: HotKeyID) -> Bool {
        guard registers else { return true }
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

    /// Push-to-talk on a key combination, pressed and let go. Also called by `demo check`.
    func pushToTalkCombination(pressed: Bool) {
        if pressed, !comboPushToTalkDown {
            comboPushToTalkDown = true
            onAction?(.pushToTalkDown)
        } else if !pressed {
            // Also when the hold was forgotten meanwhile (a wake): a recording must never go on without its key.
            comboPushToTalkDown = false
            onAction?(.pushToTalkUp)
        }
    }

    /// A registered combination. Also called by `demo check`.
    func handleHotKey(_ rawID: UInt32, pressed: Bool, at time: TimeInterval) {
        guard !isPaused, let id = HotKeyID(rawValue: rawID) else { return }
        // macOS keeps a combination's key press from the monitors (D-5), so the hold of a single key that is part of it, such as
        // right ⌥ for ⌥T, learns here that it was a shortcut, before the combination acts (#305, D-161). Esc has its own cancel.
        if pressed, id != .escape { keyPressed(at: Self.date(ofEvent: time)) }
        switch id {
        case .pushToTalk:
            pushToTalkCombination(pressed: pressed)
        case .toggle:
            if pressed { onAction?(.toggle) }
        case .escape:
            if pressed { onAction?(.cancel) }
        case .pasteLast:
            if pressed { onAction?(.pasteLast) }
        case .note:
            if pressed { onAction?(.note) }
        case .translate:
            if pressed { onAction?(.translate) }
        case .readAloud:
            if pressed { onAction?(.readAloud) }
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

    /// When the key moved, not when Murmeli got to it: a microphone slow to start holds the main thread, and the second in which
    /// a hold can still be a shortcut would pass meanwhile (#305, D-161). Events count in seconds since the Mac started.
    private static func date(ofEvent time: TimeInterval) -> Date {
        Date(timeIntervalSinceReferenceDate: time > 0 ? time : ProcessInfo.processInfo.systemUptime)
    }

    /// The single key of push to talk is down, also once its hold became a shortcut.
    var isPushToTalkKeyDown: Bool { pushToTalkHold.isDown }

    /// A regular key went down: a hold it belongs to was a shortcut, not push to talk or a tap.
    private func keyPressed(at now: Date) {
        let actions = pushToTalkHold.keyDown(at: now)
        // The taps end without a word.
        _ = toggleHold.keyDown(at: now)
        _ = pasteLastHold.keyDown(at: now)
        _ = noteHold.keyDown(at: now)
        _ = translateHold.keyDown(at: now)
        _ = readAloudHold.keyDown(at: now)
        if actions.contains(.pushToTalkCancelled) { onAction?(.pushToTalkCancelled) }
    }

    /// Also called by `demo check`.
    func handle(_ event: NSEvent) {
        guard !isPaused else { return }
        // Murmeli's own ⌘V is no key you typed: it must not end a hold that waits for that paste (#283).
        if event.type == .keyDown,
           event.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) == Int64(getpid()) { return }
        // Work on the trackers first and emit actions only after both are updated,
        // so an action handler can never observe or overlap a half-updated hold.
        var actions: [ModifierHoldTracker.Action] = []
        var pasteActions: [ModifierHoldTracker.Action] = []
        var noteActions: [ModifierHoldTracker.Action] = []
        var translateActions: [ModifierHoldTracker.Action] = []
        var readAloudActions: [ModifierHoldTracker.Action] = []
        let now = Self.date(ofEvent: event.timestamp)
        switch event.type {
        case .flagsChanged:
            let raw = UInt(event.modifierFlags.rawValue)
            if let key = pushToTalk?.modifierKey {
                actions += pushToTalkHold.flagsChanged(key: key, companion: translateKey, keyCode: event.keyCode, rawFlags: raw,
                                                       at: now)
            }
            if let key = toggle?.modifierKey {
                actions += toggleHold.flagsChanged(key: key, keyCode: event.keyCode, rawFlags: raw, at: now)
            }
            if let key = pasteLast?.modifierKey {
                pasteActions += pasteLastHold.flagsChanged(key: key, keyCode: event.keyCode, rawFlags: raw, at: now)
            }
            if let key = note?.modifierKey {
                noteActions += noteHold.flagsChanged(key: key, keyCode: event.keyCode, rawFlags: raw, at: now)
            }
            if let key = translate?.modifierKey {
                translateActions += translateHold.flagsChanged(key: key, keyCode: event.keyCode, rawFlags: raw, at: now)
            }
            if let key = readAloud?.modifierKey {
                readAloudActions += readAloudHold.flagsChanged(key: key, keyCode: event.keyCode, rawFlags: raw, at: now)
            }
        case .keyDown:
            keyPressed(at: now)
        default:
            break
        }
        for action in actions {
            switch action {
            case .pushToTalkDown: onAction?(.pushToTalkDown)
            case .pushToTalkUp: onAction?(.pushToTalkUp)
            case .pushToTalkCancelled: onAction?(.pushToTalkCancelled)
            case .pushToTalkTranslate: onAction?(.pushToTalkTranslate)
            case .toggle: onAction?(.toggle)
            }
        }
        // Its own tracker's tap pastes; it never starts hands-free.
        for action in pasteActions where action == .toggle {
            onAction?(.pasteLast)
        }
        for action in noteActions where action == .toggle {
            onAction?(.note)
        }
        for action in translateActions where action == .toggle {
            onAction?(.translate)
        }
        for action in readAloudActions where action == .toggle {
            onAction?(.readAloud)
        }
    }
}
