import AppKit
import MurmeliKit
import SwiftUI

/// What a page deleted last, and the way back (#216, D-114): the message at its bottom with Undo, and ⌘Z for every delete since the
/// page was opened. Both run the same step, so nothing comes back twice. Each page has its own; the steps and the message go
/// when you leave the page or close the window, so ⌘Z in Notes never brings back a dictation.
@MainActor
final class UndoMessages: ObservableObject {
    struct Message: Equatable, Identifiable {
        let id: Int
        let text: String
        let hasUndo: Bool
    }

    @Published private(set) var shown: Message?

    private var clock: UndoMessageClock?
    private var ending: Task<Void, Never>?
    private var count = 0
    /// Every delete that can come back, oldest first: the undo manager doesn't keep its targets.
    private var steps: [UndoStep] = []
    /// The window's undo manager, set once the page is in a window.
    fileprivate(set) weak var undoManager: UndoManager?
    /// What holds the message: the pointer on it, the keyboard in it.
    private var holders: Set<String> = []

    /// Says what was deleted and registers the way back.
    /// - Parameters:
    ///   - text: Shown and read out; may hold a word of yours, so it is never logged.
    ///   - undo: Puts it back; returns whether anything came back.
    ///   - redo: Deletes it again after ⌘Z.
    func deleted(_ text: String, undo: @escaping () -> Bool, redo: @escaping () -> Void) {
        let step = UndoStep(undo: undo, redo: redo)
        steps.append(step)
        register(step)
        show(text, hasUndo: true)
    }

    /// A message without a way back ("Copied"). Not over a message with Undo, whose button would go before its time; ⌘Z is
    /// there either way.
    /// - Parameter seconds: how long it stays, for one that takes longer to read.
    func say(_ text: String, seconds: TimeInterval = UndoMessageClock.plain) {
        guard shown?.hasUndo != true else { return }
        show(text, hasUndo: false, seconds: seconds)
    }

    /// The message's button: the delete it names, also when ⌘Z would now undo something else.
    func undoShown() {
        guard let message = shown, message.hasUndo, let step = steps.last else { return }
        undoManager?.removeAllActions(withTarget: step)
        run(step)
    }

    /// Forgets every step and the message: the page was left, or what could come back was cleared.
    func clear() {
        for step in steps { undoManager?.removeAllActions(withTarget: step) }
        steps = []
        hide()
    }

    func hold(_ who: String) {
        holders.insert(who)
        clock?.hold(now: Date())
        ending?.cancel()
    }

    func release(_ who: String) {
        holders.remove(who)
        guard holders.isEmpty else { return }
        clock?.release(now: Date())
        schedule()
    }

    private func register(_ step: UndoStep) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: step) { [weak self] step in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.undoManager?.registerUndo(withTarget: step) { step in MainActor.assumeIsolated { step.redo() } }
                self.undoManager?.setActionName(String(localized: "Delete"))
                self.run(step)
            }
        }
        undoManager.setActionName(String(localized: "Delete"))
    }

    private func run(_ step: UndoStep) {
        let isLast = steps.last === step
        if undoManager?.isUndoing != true { steps.removeAll { $0 === step } }
        let back = step.undo()
        UIProbe.saw("undo.done", item: back ? "back" : "nothing")
        if isLast { hide() }
    }

    private func show(_ text: String, hasUndo: Bool, seconds: TimeInterval = UndoMessageClock.withUndo) {
        count += 1
        holders = []
        shown = Message(id: count, text: text, hasUndo: hasUndo)
        clock = UndoMessageClock(seconds: seconds, now: Date())
        schedule()
        UIProbe.saw("undo.message", item: hasUndo ? "undo" : "plain")
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    private func hide() {
        ending?.cancel()
        shown = nil
        clock = nil
        holders = []
    }

    private func schedule() {
        ending?.cancel()
        guard let left = clock?.remaining(now: Date()) else { return }
        let id = shown?.id
        ending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(left))
            guard !Task.isCancelled, let self, self.shown?.id == id, self.holders.isEmpty else { return }
            self.hide()
        }
    }
}

private struct UndoMessagesKey: EnvironmentKey {
    static let defaultValue: UndoMessages? = nil
}

extension EnvironmentValues {
    /// The messages of the page around a view: the settings' pages share one, drawn over them and not in what scrolls.
    var undoMessages: UndoMessages? {
        get { self[UndoMessagesKey.self] }
        set { self[UndoMessagesKey.self] = newValue }
    }
}

/// The shown page's messages for the UI checks, set only while a check records.
@MainActor
enum UndoHooks {
    static weak var latest: UndoMessages?
}

/// One delete and its way back.
@MainActor
private final class UndoStep {
    let undo: () -> Bool
    let redo: () -> Void

    init(undo: @escaping () -> Bool, redo: @escaping () -> Void) {
        self.undo = undo
        self.redo = redo
    }
}

/// The message itself (the design system's Undo message): 40 pt high, raised, 20 pt from the page's bottom.
struct UndoMessageView: View {
    @ObservedObject var messages: UndoMessages
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    /// Where VoiceOver is on the message: it stays while VoiceOver reads it, as for the pointer and the keyboard.
    @AccessibilityFocusState private var voiceOver: Part?

    private enum Part: Hashable { case text, button }

    static let height: CGFloat = 40

    var body: some View {
        ZStack(alignment: .bottom) {
            UndoAnchor(messages: messages).frame(width: 0, height: 0).accessibilityHidden(true)
            if let message = messages.shown {
                HStack(spacing: DesignScale.m) {
                    Text(verbatim: message.text)
                        // Two for a hint; what was deleted stays on one beside its button.
                        .lineLimit(message.hasUndo ? 1 : 2)
                        .truncationMode(.middle)
                        .padding(.vertical, message.hasUndo ? 0 : DesignScale.s)
                        .accessibilityFocused($voiceOver, equals: .text)
                        .uiProbeFrame("undo.text", item: "")
                    if message.hasUndo {
                        Button("Undo") { messages.undoShown() }
                            .buttonStyle(.look)
                            .focused($focused)
                            .accessibilityFocused($voiceOver, equals: .button)
                            .uiProbeFrame("undo.button", item: "")
                    }
                }
                .padding(.leading, DesignScale.l)
                .padding(.trailing, message.hasUndo ? DesignScale.xs + 1 : DesignScale.l)
                .frame(minHeight: Self.height)
                .background(.look(.surfaceRaised), in: RoundedRectangle(cornerRadius: DesignScale.groupRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DesignScale.groupRadius, style: .continuous).strokeBorder(.look(.separator)))
                .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
                .onHover { $0 ? messages.hold("pointer") : messages.release("pointer") }
                .onChange(of: focused) { _, now in now ? messages.hold("keyboard") : messages.release("keyboard") }
                .onChange(of: voiceOver) { _, now in now != nil ? messages.hold("voiceOver") : messages.release("voiceOver") }
                .accessibilityElement(children: .contain)
                .padding(.horizontal, DesignScale.l)
                .padding(.bottom, 20)
                .id(message.id)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8)))
            }
        }
        .animation(.easeOut(duration: 0.18), value: messages.shown)
        .murmeliLook()
    }
}

extension View {
    /// The page's message and its ⌘Z steps; both go with the page.
    func undoMessage(_ messages: UndoMessages) -> some View {
        overlay(alignment: .bottom) { UndoMessageView(messages: messages) }
            .onDisappear { messages.clear() }
    }
}

/// The message over an AppKit page (the settings): it takes clicks only where the message is.
final class UndoMessageHost: NSHostingView<UndoMessageView> {
    private let messages: UndoMessages

    init(messages: UndoMessages) {
        self.messages = messages
        super.init(rootView: UndoMessageView(messages: messages))
        safeAreaRegions = []
        sizingOptions = []
    }

    @available(*, unavailable)
    required init(rootView: UndoMessageView) { fatalError("init(rootView:) is not used") }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Room for the message, its distance from the bottom and its shadow.
    static let height: CGFloat = UndoMessageView.height + 48

    /// Only the message itself, 20 pt above the bottom: the strip around it lets clicks through to the page.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard messages.shown != nil else { return nil }
        let size = fittingSize, local = convert(point, from: superview)
        let bottom = isFlipped ? bounds.maxY - 20 : bounds.minY + 20
        let vertical = isFlipped ? (bottom - UndoMessageView.height)...bottom : bottom...(bottom + UndoMessageView.height)
        return abs(local.x - bounds.midX) <= size.width / 2 && vertical.contains(local.y) ? super.hitTest(point) : nil
    }
}

/// Gives the page's messages the window's undo manager, and ends them when the window closes.
struct UndoAnchor: NSViewRepresentable {
    let messages: UndoMessages

    func makeNSView(context: Context) -> NSView { AnchorView(messages: messages) }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class AnchorView: NSView {
        let messages: UndoMessages
        private var closing: NSObjectProtocol?

        init(messages: UndoMessages) {
            self.messages = messages
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let closing { NotificationCenter.default.removeObserver(closing) }
            closing = nil
            guard let window else { return }
            messages.undoManager = window.undoManager
            if UIProbe.isRecording { UndoHooks.latest = messages }
            closing = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak messages] _ in
                MainActor.assumeIsolated { messages?.clear() }
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
