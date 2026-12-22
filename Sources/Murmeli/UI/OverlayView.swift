import MurmeliKit
import SwiftUI

/// The floating pill at one of the four edge centres of the screen (#263, D-136), made of Liquid Glass: a status light
/// and a waveform that ripples out from the centre with your voice, and the live text in a second piece of glass next to
/// it, above the pill, below it at the top. Between states the glass morphs: listening, transcribing, rewriting (#38),
/// then a checkmark as the pill shrinks to a circle.
struct OverlayView: View {
    @ObservedObject var model: OverlayModel
    @Namespace private var glass

    var body: some View {
        GlassGroup(spacing: 10) {
            // Above or below the pill at the bottom and top, beside it towards the screen's middle at the left and right
            // (#273, D-140). One layout that changes, so the pill keeps its identity and its glass morphs when it turns.
            stack {
                if showsSideText, model.place == .bottom || model.place == .right { preview }
                if model.phase != .hidden {
                    Pill(model: model)
                        .glassSurface(Capsule(), id: "pill", in: glass)
                        // Where a click stops the recording (#230).
                        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { model.pillFrame = $0 }
                        .modifier(PillButton(label: buttonLabel, press: press))
                        // While rewriting, a soft glow in the waveform colours turns around the pill (#161).
                        .background {
                            if model.phase.isRewriting {
                                RewritingGlow(still: model.reduceMotion)
                                    .transition(.opacity)
                            }
                        }
                        .transition(.scale(scale: 0.5, anchor: edge).combined(with: .opacity))
                }
                // At the top the live text goes below the pill, so it stays on the screen; at the left, to its right.
                if showsSideText, model.place == .top || model.place == .left { preview }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: frameAlignment)
        .padding(edgeSet, 18)
        .animation(model.reduceMotion ? .easeInOut(duration: 0.2) : OverlayMotion.phaseAnimation, value: model.phase)
        .animation(model.reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.36, dampingFraction: 0.86),
                   value: showsSideText)
    }

    /// What the pill is for VoiceOver while a click on it does something: the stop button of a recording (#230), or the message
    /// that offers something, such as trying again (#289).
    private var buttonLabel: String? {
        if model.phase == .listening { return String(localized: "Stop dictation") }
        if case .message(let text, _) = model.phase, model.onMessageClick != nil { return text }
        return nil
    }

    private func press() {
        if model.phase == .listening {
            model.onStop?()
        } else if let action = model.onMessageClick {
            model.onMessageClick = nil
            action()
        }
    }

    /// The pill stands upright at the left and right (#273, D-140).
    private var upright: Bool { model.place == .left || model.place == .right }

    private var stack: AnyLayout {
        upright ? AnyLayout(HStackLayout(alignment: .center, spacing: 10))
            : AnyLayout(VStackLayout(alignment: .center, spacing: 10))
    }

    /// At the side a message's text shows in the bubble beside the upright pill, which keeps only its symbol.
    private var sideMessage: String? {
        if upright, case .message(let text, _) = model.phase { return text }
        return nil
    }

    private var showsSideText: Bool { showsPreview || sideMessage != nil }

    private var preview: some View {
        PreviewBubble(text: sideMessage ?? model.notice ?? model.previewText,
                      shimmer: model.phase.isRewriting && model.notice == nil && !model.reduceMotion,
                      hugs: upright, truncation: sideMessage == nil && model.notice == nil ? .head : .tail)
            .glassSurface(RoundedRectangle(cornerRadius: 20, style: .continuous), id: "preview", in: glass)
            .transition(.blurReplace.combined(with: .move(edge: previewEdge)))
    }

    private var previewEdge: Edge {
        switch model.place {
        case .bottom: .bottom
        case .top: .top
        case .left: .leading
        case .right: .trailing
        }
    }

    /// The pill and its text hug the place's edge (#263).
    private var frameAlignment: Alignment {
        switch model.place {
        case .bottom: .bottom
        case .top: .top
        case .left: .leading
        case .right: .trailing
        }
    }

    private var edgeSet: Edge.Set {
        switch model.place {
        case .bottom: .bottom
        case .top: .top
        case .left: .leading
        case .right: .trailing
        }
    }

    private var edge: UnitPoint {
        switch model.place {
        case .bottom: .bottom
        case .top: .top
        case .left: .leading
        case .right: .trailing
        }
    }

    private var showsPreview: Bool {
        guard !model.previewText.isEmpty || model.notice != nil else { return false }
        return model.phase == .listening || model.phase == .transcribing || model.phase.isRewriting
    }
}

extension OverlayModel.Phase {
    var isRewriting: Bool {
        self == .rewriting
    }
}

/// The spring between the pill's phases, and how long it takes to come to rest, so the panel is put away only
/// once the collapse after the checkmark has finished (#56).
enum OverlayMotion {
    static let phaseSpring = Spring(response: 0.42, dampingRatio: 0.74)
    static let phaseAnimation = Animation.spring(phaseSpring)
    /// Until the pill no longer moves visibly; the fades of Reduce Motion take 0.2 s.
    static var collapseDuration: TimeInterval {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.25 : phaseSpring.settlingDuration
    }
}

enum OverlayPalette {
    static let cyan = Color(red: 0.30, green: 0.78, blue: 1.0)
    static let indigo = Color(red: 0.47, green: 0.42, blue: 1.0)
    static let pink = Color(red: 1.0, green: 0.36, blue: 0.62)
    /// The menu bar's dot and the meeting bar's Stop; the pill no longer uses red (#161).
    static let recording = Color(red: 1.0, green: 0.27, blue: 0.27)
    static let done = Color(red: 0.20, green: 0.80, blue: 0.45)
}

// MARK: - Glass

/// Groups glass shapes so they blend and morph into each other (macOS 26 and later).
private struct GlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

private extension View {
    /// Liquid Glass on macOS 26 and later, a frosted material before.
    @ViewBuilder
    func glassSurface<S: InsettableShape>(_ shape: S, id: String, in namespace: Namespace.ID) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape)
                .glassEffectID(id, in: namespace)
        } else {
            background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.primary.opacity(0.08), lineWidth: 1))
                .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
        }
    }
}

/// While a click on it does something, the pill is one button for VoiceOver with that name (#230, #289).
private struct PillButton: ViewModifier {
    let label: String?
    let press: () -> Void

    // One structure for every state, only the values change: an `if` here would give the pill a new identity at
    // each change of state, and its symbols and glass would no longer animate from one state to the next.
    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: label != nil ? .ignore : .contain)
            .accessibilityLabel(Text(verbatim: label ?? ""))
            .accessibilityAddTraits(label != nil ? .isButton : [])
            .accessibilityAction { if label != nil { press() } }
    }
}

// MARK: - Pill

private struct Pill: View {
    @ObservedObject var model: OverlayModel

    var body: some View {
        // While rewriting the model shares the GPU, and the slow weaving wave needs no more than 60 frames (#56).
        TimelineView(.animation(minimumInterval: model.phase.isRewriting ? 1.0 / 60.0 : 1.0 / 120.0,
                                paused: model.reduceMotion)) { timeline in
            let time = model.reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            // With Reduce Motion the halo stands still (#161).
            let level = model.phase == .listening && !model.reduceMotion ? model.meter.smoothed : 0

            // Upright at the left and right (#273, D-140): the light at the top, the wave below it.
            let layout = upright ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                StatusLight(phase: model.phase, level: level, isNote: model.isNote, pointerOver: model.pointerOver,
                            reduceMotion: model.reduceMotion)
                trailing(time: time)
            }
            .padding(upright ? .top : .leading, 7)
            .padding(upright ? .bottom : .trailing, isCompact || sideSymbolOnly ? 7 : 16)
            .frame(width: upright ? 44 : nil)
            .frame(minHeight: upright ? nil : 44)
        }
        .fixedSize()
    }

    /// Where the wave comes from: the phase before and how long ago it changed. With Reduce Motion the
    /// wave stands still, so it shows the new phase at once.
    private func blend(at time: TimeInterval) -> Waveform.Blend {
        Waveform.Blend(from: model.previousPhase,
                       elapsed: model.reduceMotion ? .infinity : time - model.phaseChanged)
    }

    /// The pill shrinks to a circle around the checkmark when the text is in.
    private var isCompact: Bool { model.phase == .done }

    private var upright: Bool { model.place == .left || model.place == .right }

    /// Upright, a message keeps only its symbol; its text is in the bubble beside (#273).
    private var sideSymbolOnly: Bool {
        if upright, case .message = model.phase { return true }
        return false
    }

    /// The wave lies along the pill: across when horizontal, turned upright at the side.
    @ViewBuilder
    private func wave(time: TimeInterval, length: CGFloat) -> some View {
        let drawn = Waveform(time: time, history: model.meter.history, phase: model.phase, blend: blend(at: time))
            .frame(width: length, height: 26)
        if upright {
            drawn.rotationEffect(.degrees(-90)).frame(width: 26, height: length)
        } else {
            drawn
        }
    }

    @ViewBuilder
    private func trailing(time: TimeInterval) -> some View {
        switch model.phase {
        case .message where upright:
            EmptyView()
        case .message(let text, _):
            // One line as before; a longer message takes a second one instead of being cut (#284, D-150).
            WrapWidth(maxWidth: OverlayController.messageWidth) {
                Text(text)
                    .font(Font(OverlayController.messageFont))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(.vertical, 6)
            .transition(.blurReplace)
        case .done, .hidden:
            EmptyView()
        case .listening where model.isNote && upright:
            // Upright, a voice note shows its symbol and the wave, without the word (#273).
            wave(time: time, length: 124)
                .transition(.blurReplace.combined(with: .scale(0.6, anchor: .top)))
        case .listening where model.isNote:
            // A voice note (#85): the wave and the word "Note", so it never looks like a dictation.
            HStack(spacing: 8) {
                Waveform(time: time, history: model.meter.history, phase: model.phase, blend: blend(at: time))
                    .frame(width: 84, height: 26)
                Text("Note")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .fixedSize()
            }
            .transition(.blurReplace.combined(with: .scale(0.8, anchor: .leading)))
        default:
            // Rewriting and translating have no label and keep the full wave (#161).
            wave(time: time, length: 124)
                .transition(.blurReplace.combined(with: .scale(0.6, anchor: upright ? .top : .leading)))
        }
    }
}

/// The round light at the start of the pill: a soft pink circle with the microphone and a halo that grows with your
/// voice while listening (no red, #161), a moving waveform symbol while transcribing, indigo with one sparkle while
/// rewriting, a checkmark drawn in when done.
private struct StatusLight: View {
    let phase: OverlayModel.Phase
    let level: CGFloat
    var isNote = false
    /// The pointer is on the listening pill: a click stops it, so the microphone becomes a stop square (#230).
    var pointerOver = false
    var reduceMotion = false
    /// The microphone's pink depends on the background: on light glass the waveform pink reads at only 2.4:1 against
    /// its own soft circle, so light mode uses a deeper pink (3.8:1), and Increase Contrast a deeper one still
    /// (4.9:1). The circle stays soft; the symbol and the halo get stronger (#161).
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    private var listeningPink: Color {
        switch (scheme, contrast) {
        case (.dark, .increased): return Color(red: 1.0, green: 0.52, blue: 0.72)
        case (.dark, _): return OverlayPalette.pink
        case (_, .increased): return Color(red: 0.76, green: 0.09, blue: 0.42)
        default: return Color(red: 0.84, green: 0.20, blue: 0.50)
        }
    }

    var body: some View {
        ZStack {
            if phase == .listening {
                // Soft: the pink at 16 %, so it reads as listening, not as an alarm.
                Circle()
                    .fill(OverlayPalette.pink.opacity(0.16))
                // A pink halo at 40 % that grows with your voice.
                Circle()
                    .stroke(listeningPink.opacity(contrast == .increased ? 0.7 : 0.4), lineWidth: 2)
                    .scaleEffect(1 + level * 0.55)
            } else {
                Circle()
                    .fill(fill.gradient)
                    .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
            }
            symbol
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(phase == .listening ? listeningPink : .white)
        }
        .frame(width: 30, height: 30)
        .scaleEffect(phase == .listening ? 1 + level * 0.08 : 1)
        .animation(.easeOut(duration: 0.08), value: level)
        .animation(.smooth(duration: 0.3), value: fill)
        // With Reduce Motion the stop square is there at once (#230).
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: pointerOver)
    }

    private var fill: Color {
        switch phase {
        case .listening: return OverlayPalette.pink
        case .transcribing: return OverlayPalette.indigo
        case .rewriting: return OverlayPalette.indigo
        case .done: return OverlayPalette.done
        default: return Color(white: 0.45)
        }
    }

    @ViewBuilder
    private var symbol: some View {
        switch phase {
        case .done:
            if #available(macOS 26, *) {
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
                    .transition(.symbolEffect(.drawOn))
            } else {
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
                    .transition(.scale.combined(with: .opacity))
            }
        case .transcribing:
            Image(systemName: "waveform")
                .symbolEffect(.variableColor.iterative.reversing, options: .repeating)
                .transition(.blurReplace)
        case .rewriting:
            Image(systemName: "sparkle")
                .symbolEffect(.pulse, options: .repeating)
                .transition(.blurReplace)
        case .message(_, let name):
            Image(systemName: name)
                .transition(.blurReplace)
        case .listening where pointerOver:
            Image(systemName: "stop.fill")
                .transition(reduceMotion ? AnyTransition.identity : AnyTransition(.blurReplace))
        default:
            Image(systemName: phase == .listening && isNote ? "note.text" : "mic.fill")
                .transition(reduceMotion ? AnyTransition.identity : AnyTransition(.blurReplace))
        }
    }
}

/// Bars mirrored around the centre. The newest level sits in the middle and older levels travel
/// outward, so speech looks like ripples. While transcribing the bars turn into a running wave; while
/// rewriting, two slower waves weave through each other and the colours drift across. The meeting bar draws the
/// listening wave too (#274).
struct Waveform: View {
    let time: TimeInterval
    let history: [CGFloat]
    let phase: OverlayModel.Phase
    /// The phase it comes from: each bar, the colours and the opacity blend over `OverlayBlend.duration`
    /// instead of switching in one frame (#56).
    var blend = Blend(from: .hidden, elapsed: .infinity)

    struct Blend {
        let from: OverlayModel.Phase
        let elapsed: TimeInterval
    }

    var body: some View {
        Canvas { context, size in
            let perSide = history.count
            let count = perSide * 2
            let spacing: CGFloat = 2.4
            let barWidth = max(1.5, (size.width - spacing * CGFloat(count - 1)) / CGFloat(count))
            let midY = size.height / 2
            let minHeight: CGFloat = 3

            let gradient = Gradient(colors: [OverlayPalette.cyan, OverlayPalette.indigo, OverlayPalette.pink,
                                             OverlayPalette.indigo, OverlayPalette.cyan])
            // While rewriting the colours drift: the gradient slides back and forth under the bars.
            let drift = CGFloat(mixed { $0.isRewriting ? sin(time * 1.6) : 0 }) * size.width * 0.5
            let shading = GraphicsContext.Shading.linearGradient(
                gradient, startPoint: CGPoint(x: drift, y: 0), endPoint: CGPoint(x: size.width + drift, y: 0))

            var path = Path()
            for index in 0..<count {
                let distance = index < perSide ? perSide - 1 - index : index - perSide
                let value = CGFloat(mixed { Double(Self.value(of: $0, index: index, distance: distance,
                                                               perSide: perSide, time: time, history: history)) })
                let height = max(minHeight, value * size.height)
                let x = CGFloat(index) * (barWidth + spacing)
                let rect = CGRect(x: x, y: midY - height / 2, width: barWidth, height: height)
                path.addRoundedRect(in: rect, cornerSize: CGSize(width: barWidth / 2, height: barWidth / 2))
            }
            context.fill(path, with: shading)
        }
        .opacity(mixed { $0 == .transcribing ? 0.7 : 1 })
    }

    /// A value of the current phase, blended from the same value of the phase before.
    private func mixed(_ value: (OverlayModel.Phase) -> Double) -> Double {
        guard blend.elapsed < OverlayBlend.duration, blend.from != phase else { return value(phase) }
        return OverlayBlend.mix(from: value(blend.from), to: value(phase), elapsed: blend.elapsed)
    }

    /// One bar's height (0 to 1) in a phase.
    private static func value(of phase: OverlayModel.Phase, index: Int, distance: Int, perSide: Int,
                              time: TimeInterval, history: [CGFloat]) -> CGFloat {
        let fromCentre = CGFloat(distance) / CGFloat(max(perSide - 1, 1))
        let envelope = 0.35 + 0.65 * cos(fromCentre * .pi / 2)
        switch phase {
        case .transcribing:
            return 0.16 + 0.24 * CGFloat(0.5 + 0.5 * sin(time * 9 - Double(index) * 0.55))
        case .rewriting:
            let first = 0.5 + 0.5 * sin(time * 4.2 - Double(index) * 0.42)
            let second = 0.5 + 0.5 * sin(time * 2.6 + Double(index) * 0.31)
            return 0.14 + 0.62 * CGFloat(first * second) * envelope
        default:
            let wobble = CGFloat(sin(time * 7 + Double(index) * 0.9)) * 0.06 * history[0]
            return min(1, history[min(distance, perSide - 1)] * envelope * 1.15 + wobble)
        }
    }
}

/// A soft glow in the waveform colours, blurred, that turns once around the pill every 3 seconds while rewriting
/// (#161); with Reduce Motion it stands still.
private struct RewritingGlow: View {
    let still: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: still)) { timeline in
            let turn = still ? 0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3) / 3
            // A ring at the pill's edge, not a fill: the glass is see-through, and the glow belongs around it.
            Capsule()
                .strokeBorder(AngularGradient(colors: [OverlayPalette.pink, OverlayPalette.indigo, OverlayPalette.cyan,
                                                       OverlayPalette.pink],
                                              center: .center, angle: .degrees(turn * 360)),
                              lineWidth: 6)
                .padding(-3)
                .blur(radius: 6)
                .opacity(0.75)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Live text

private struct PreviewBubble: View {
    let text: String
    /// While rewriting: a band of colour sweeps over the text, as if it were being rewritten.
    var shimmer = false
    /// Beside the upright pill the bubble hugs its text, at most 560 pt, so it stays next to the pill (#273).
    var hugs = false
    /// Live text drops its oldest words; a message beside the pill keeps its start (#273).
    var truncation: Text.TruncationMode = .head

    var body: some View {
        if shimmer {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                let sweep = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                label.foregroundStyle(LinearGradient(
                    stops: [.init(color: .primary, location: 0),
                            .init(color: .primary, location: max(0, sweep - 0.18)),
                            .init(color: OverlayPalette.pink, location: sweep),
                            .init(color: .primary, location: min(1, sweep + 0.18)),
                            .init(color: .primary, location: 1)],
                    startPoint: .leading, endPoint: .trailing))
            }
        } else {
            label.foregroundStyle(.primary)
        }
    }

    private var label: some View {
        Text(text)
            .font(.system(size: 14, weight: .medium))
            .lineLimit(2)
            .truncationMode(truncation)
            .multilineTextAlignment(.center)
            .contentTransition(.opacity)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .modifier(BubbleWidth(hugs: hugs))
            .fixedSize(horizontal: false, vertical: true)
            .animation(.easeOut(duration: 0.18), value: text)
    }
}

/// The bubble's width: up to 560 pt wide above and below the pill, its text's own width (at most 560 pt) beside it (#273).
private struct BubbleWidth: ViewModifier {
    let hugs: Bool

    func body(content: Content) -> some View {
        if hugs {
            CappedWidth(cap: 560) { content }
        } else {
            content.frame(maxWidth: 560)
        }
    }
}
