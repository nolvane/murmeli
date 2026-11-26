import SwiftUI

/// The floating pill at the bottom of the screen: a glowing orb and a waveform that ripples out
/// from the centre with your voice, an aurora glow that breathes with the level, and the live text above.
struct OverlayView: View {
    @ObservedObject var model: OverlayModel

    var body: some View {
        VStack(spacing: 10) {
            if showsPreview {
                PreviewBubble(text: model.previewText)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if model.phase != .hidden {
                Pill(model: model)
                    .transition(.scale(scale: 0.6, anchor: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, 14)
        .animation(.spring(response: 0.38, dampingFraction: 0.72), value: model.phase)
        .animation(.easeOut(duration: 0.2), value: showsPreview)
    }

    private var showsPreview: Bool {
        guard !model.previewText.isEmpty else { return false }
        return model.phase == .listening || model.phase == .transcribing
    }
}

enum OverlayPalette {
    static let cyan = Color(red: 0.36, green: 0.86, blue: 1.0)
    static let indigo = Color(red: 0.52, green: 0.47, blue: 1.0)
    static let pink = Color(red: 1.0, green: 0.38, blue: 0.66)
    static let amber = Color(red: 1.0, green: 0.66, blue: 0.32)
    static let mint = Color(red: 0.36, green: 0.92, blue: 0.62)

    static let aurora: [Color] = [cyan, indigo, pink, amber, cyan]
}

private struct Pill: View {
    @ObservedObject var model: OverlayModel

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 120.0, paused: false)) { timeline in
            let time = model.reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            let level = model.phase == .listening ? model.meter.smoothed : 0.25

            HStack(spacing: 10) {
                Orb(time: time, level: level, phase: model.phase)
                    .frame(width: 22, height: 22)
                trailing(time: time)
            }
            .padding(.leading, 10)
            .padding(.trailing, 14)
            .frame(height: 42)
            .background(PillBackground(time: time, level: level, phase: model.phase))
        }
        .fixedSize()
    }

    @ViewBuilder
    private func trailing(time: TimeInterval) -> some View {
        switch model.phase {
        case .message(let text, _):
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
                .frame(maxWidth: 380)
        default:
            Waveform(time: time, history: model.meter.history, phase: model.phase)
                .frame(width: 128, height: 26)
        }
    }
}

private struct PillBackground: View {
    let time: TimeInterval
    let level: CGFloat
    let phase: OverlayModel.Phase

    var body: some View {
        let angle = Angle.degrees(time * 50)
        let glow: Double = {
            switch phase {
            case .listening: return 0.28 + Double(level) * 0.55
            case .transcribing: return 0.35 + 0.15 * sin(time * 5)
            case .done: return 0.4
            default: return 0.18
            }
        }()

        ZStack {
            // Aurora glow that breathes with your voice.
            Capsule()
                .fill(AngularGradient(colors: glowColors, center: .center, angle: angle))
                .blur(radius: 14)
                .scaleEffect(x: 1.04 + level * 0.08, y: 1.1 + level * 0.35)
                .opacity(glow)

            Capsule()
                .fill(Color(white: 0.06).opacity(0.92))

            Capsule()
                .strokeBorder(
                    AngularGradient(colors: glowColors, center: .center, angle: angle),
                    lineWidth: 1)
                .opacity(0.35 + Double(level) * 0.5)
        }
    }

    private var glowColors: [Color] {
        if phase == .done { return [OverlayPalette.mint, OverlayPalette.cyan, OverlayPalette.mint] }
        if case .message = phase { return [Color.white.opacity(0.5), Color.white.opacity(0.2), Color.white.opacity(0.5)] }
        return OverlayPalette.aurora
    }
}

private struct Orb: View {
    let time: TimeInterval
    let level: CGFloat
    let phase: OverlayModel.Phase

    var body: some View {
        ZStack {
            switch phase {
            case .done:
                Circle().fill(OverlayPalette.mint.opacity(0.22))
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(OverlayPalette.mint)
                    .transition(.scale.combined(with: .opacity))
            case .message(_, let symbol):
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            default:
                let speed = phase == .transcribing ? 260.0 : 70.0
                let pulse = phase == .transcribing ? 0.08 * sin(time * 7) : 0
                Circle()
                    .fill(AngularGradient(colors: OverlayPalette.aurora, center: .center,
                                          angle: .degrees(time * speed)))
                    .blur(radius: 3)
                    .scaleEffect(1.0 + level * 0.45 + pulse)
                    .opacity(0.9)
                Circle()
                    .fill(RadialGradient(colors: [.white.opacity(0.95), .white.opacity(0.0)],
                                         center: .center, startRadius: 0, endRadius: 7))
                    .scaleEffect(0.55 + level * 0.5)
            }
        }
    }
}

/// Bars mirrored around the centre. The newest level sits in the middle and older levels travel
/// outward, so speech looks like ripples. While transcribing the bars turn into a running wave.
private struct Waveform: View {
    let time: TimeInterval
    let history: [CGFloat]
    let phase: OverlayModel.Phase

    var body: some View {
        Canvas { context, size in
            let perSide = history.count
            let count = perSide * 2
            let spacing: CGFloat = 2.6
            let barWidth = max(1.5, (size.width - spacing * CGFloat(count - 1)) / CGFloat(count))
            let midY = size.height / 2
            let minHeight: CGFloat = 3

            let gradient = Gradient(colors: [OverlayPalette.cyan, OverlayPalette.indigo, OverlayPalette.pink,
                                             OverlayPalette.indigo, OverlayPalette.cyan])
            let shading = GraphicsContext.Shading.linearGradient(
                gradient, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))

            var path = Path()
            for index in 0..<count {
                let distance = index < perSide ? perSide - 1 - index : index - perSide
                let fromCentre = CGFloat(distance) / CGFloat(max(perSide - 1, 1))
                let envelope = 0.35 + 0.65 * cos(fromCentre * .pi / 2)

                let value: CGFloat
                switch phase {
                case .transcribing:
                    value = 0.18 + 0.22 * CGFloat(0.5 + 0.5 * sin(time * 9 - Double(index) * 0.55))
                case .done:
                    value = 0
                default:
                    let wobble = CGFloat(sin(time * 7 + Double(index) * 0.9)) * 0.06 * history[0]
                    value = min(1, history[min(distance, perSide - 1)] * envelope * 1.15 + wobble)
                }

                let height = max(minHeight, value * size.height)
                let x = CGFloat(index) * (barWidth + spacing)
                let rect = CGRect(x: x, y: midY - height / 2, width: barWidth, height: height)
                path.addRoundedRect(in: rect, cornerSize: CGSize(width: barWidth / 2, height: barWidth / 2))
            }
            context.fill(path, with: shading)
        }
    }
}

private struct PreviewBubble: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 13.5, weight: .medium))
            .foregroundStyle(.white.opacity(0.94))
            .lineLimit(2)
            .truncationMode(.head)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .frame(maxWidth: 560)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(white: 0.06).opacity(0.88))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(.white.opacity(0.08), lineWidth: 1)
            )
            .fixedSize(horizontal: false, vertical: true)
            .animation(.easeOut(duration: 0.15), value: text)
    }
}
