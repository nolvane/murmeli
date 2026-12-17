import AppKit
import MurmeliKit
import SwiftUI

/// Where the setup assistant is (#125, D-51): the full flow on the first launch, or only the tutorial when
/// opened again from Settings → About.
@MainActor
final class SetupAssistant: ObservableObject {
    @Published private(set) var flow = SetupSteps.full
    var onFinish: () -> Void = {}

    func start(_ steps: SetupSteps) { flow = steps }
    func next() {
        if flow.isLast { onFinish() } else { flow.advance() }
    }
    func back() { flow.goBack() }

    /// Shows one step directly, for previews and `demo check`.
    func show(_ step: SetupSteps.Step, in steps: SetupSteps = .full) {
        var flow = steps
        while flow.current != step, flow.advance() != nil {}
        self.flow = flow
    }
}

/// The setup assistant: one step per screen, Continue never blocked, so every step can be finished later
/// in Settings (#125, D-51).
struct SetupAssistantView: View {
    @ObservedObject var assistant: SetupAssistant
    @ObservedObject var settings: AppSettings
    @ObservedObject var permissions: Permissions
    @ObservedObject var engine: TranscriptionEngine
    /// The Murmeli folder made on the folder step (#200); nil in pictures and checks, which never touch Documents.
    var folders: MurmeliFolderModel? = nil

    /// The window's content below its title bar: 540 pt tall since the 14 pt text (#213), so the longest step still fits
    /// in every language. The page also reaches under the clear title bar (#239, D-127), 568 pt in all.
    static let size = NSSize(width: 540, height: 540)
    /// The step's distance from the window's top, clear of the window's buttons, and the button bar's height (D-127).
    static let top: CGFloat = 56
    static let footer: CGFloat = 62

    var body: some View {
        VStack(spacing: 0) {
            step
                // Its own height, so `demo check` can tell when a translation runs into the buttons.
                .fixedSize(horizontal: false, vertical: true)
                .uiProbeFrame("setup.content", item: assistant.flow.current.rawValue)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.horizontal, DesignScale.xxl)
                .padding(.top, Self.top)
                .id(assistant.flow.current)
                .transition(.opacity)
            RowDivider()
            buttons
                .uiProbeFrame("setup.buttons", item: "")
                .padding(.horizontal, DesignScale.xl)
                .frame(height: Self.footer)
        }
        // The page up to the window's top, under the clear title bar (#239, D-127): the window's own size, title bar included.
        .frame(width: Self.size.width)
        .frame(maxHeight: .infinity)
        // Marked again on every step, as the buttons, so `demo check` sees it per step.
        .background(Color.look(.surfaceContent).background(Color.clear.uiProbe("setup.ground").id(assistant.flow.current)))
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.2), value: assistant.flow.current)
        .murmeliLook()
        .onAppear { permissions.refresh() }
    }

    // MARK: - Steps

    @ViewBuilder private var step: some View {
        switch assistant.flow.current {
        case .microphone:
            StepPage(symbol: "mic", title: "Allow the microphone",
                     text: "Murmeli listens only while you dictate. Audio never leaves your Mac.") {
                Card { MicrophonePermissionRow(permissions: permissions) }
            }
            .uiProbe("setup.step", item: "microphone")
        case .accessibility:
            StepPage(symbol: "accessibility", title: "Allow Accessibility",
                     text: "Murmeli needs it to paste the text where your cursor is and to notice single keys such as right ⌥. Once you allow it in System Settings, this window comes back by itself.") {
                Card { AccessibilityPermissionRow(permissions: permissions) }
            }
            .uiProbe("setup.step", item: "accessibility")
        case .model:
            StepPage(symbol: "waveform", title: "The speech model",
                     text: "Runs on the Neural Engine. Downloaded once (about 600 MB), then works offline. It recognizes the language you speak by itself.") {
                Card { LabeledContent("Status") { ModelStatusView(engine: engine) } }
                HelpLine("You can go on: the download keeps running.")
            }
            .uiProbe("setup.step", item: "model")
        case .folder:
            StepPage(symbol: "folder", title: "Your Murmeli folder",
                     text: "Your dictionary, voice notes and synced settings are kept together in Documents/Murmeli, where you find them in Finder. macOS asks once for access to Documents.") {
                if let folders { Card { FolderStepRow(folders: folders) } }
            }
            .uiProbe("setup.step", item: "folder")
        case .howToDictate:
            howToDictate.uiProbe("setup.step", item: "howToDictate")
        case .done:
            StepPage(symbol: nil, marmot: true, title: "You're all set",
                     text: "Settings, the history and help are in the Murmeli icon in the menu bar. You can see this tutorial again in Settings → About.") {
                Link("Learn more", destination: AppInfo.howItWorksURL)
                    .buttonStyle(.look(.link))
                    .uiProbe("setup.learnMore")
            }
            .uiProbe("setup.step", item: "done")
        }
    }

    private var howToDictate: some View {
        StepPage(symbol: nil, title: "How to dictate", text: nil) {
            VStack(alignment: .leading, spacing: DesignScale.l) {
                PillPicture()
                    .frame(maxWidth: .infinity)
                if let pushToTalk = settings.pushToTalk {
                    Text("Hold \(KeyNames.display(pushToTalk)) and speak. Let go, and the text appears where your cursor is.")
                } else {
                    Text("Push to talk is off. Set a shortcut in Settings → Dictation.").uiProbe("setup.pushOff")
                }
                if let toggle = settings.toggle {
                    Text("Press \(KeyNames.display(toggle)) to dictate hands-free, and press it again to stop.")
                } else {
                    Text("Hands-free dictation is off. You can set a shortcut in Settings → Dictation.")
                        .uiProbe("setup.toggleOff")
                }
                if permissions.microphone != .authorized {
                    Label("Dictating works once the microphone is allowed, in Settings → General.",
                          systemImage: "exclamationmark.triangle")
                        .symbolRenderingMode(.multicolor)
                        .uiProbe("setup.microphoneMissing")
                }
                if !permissions.accessibility {
                    Label("The shortcut works once Accessibility is allowed, in Settings → General.",
                          systemImage: "exclamationmark.triangle")
                        .symbolRenderingMode(.multicolor)
                        .uiProbe("setup.accessibilityMissing")
                }
                if !engine.isReady {
                    Label("Dictating works once the speech model is ready. The menu bar icon shows how far it is.",
                          systemImage: "arrow.down.circle")
                        .foregroundStyle(.look(.textSecondary))
                        .uiProbe("setup.modelNotReady")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Buttons

    private var buttons: some View {
        HStack {
            if !assistant.flow.isFirst {
                Button("Back") { assistant.back() }
                    .background(Color.clear.uiProbe("setup.back", item: assistant.flow.current.rawValue)
                        .id(assistant.flow.current))
            }
            Spacer()
            if assistant.flow.steps.count > 1 {
                StepDots(count: assistant.flow.steps.count, current: assistant.flow.index)
            }
            Spacer()
            Button(assistant.flow.isLast ? "Finish" : "Continue") { assistant.next() }
                .buttonStyle(.look(.main))
                .keyboardShortcut(.defaultAction)
                // Marked again on every step (the button itself stays), so `demo check` sees it per step.
                .background(Color.clear.uiProbe(assistant.flow.isLast ? "setup.finish" : "setup.continue",
                                                       item: assistant.flow.current.rawValue)
                    .id(assistant.flow.current))
        }
    }
}

/// One screen: a symbol, a title, one or two lines why, and the step's own content.
private struct StepPage<Content: View>: View {
    let symbol: String?
    /// The filled marmot in place of a symbol (the done step, #130, D-69).
    var marmot = false
    let title: LocalizedStringKey
    let text: LocalizedStringKey?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: DesignScale.m) {
            if marmot {
                MarmotFigure().frame(height: 64, alignment: .leading)
            } else if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 30, weight: .regular))
                    .foregroundStyle(.look(.accent))
            }
            // The app style's setup title (#157, D-70).
            Text(title).font(.look(.setupTitle))
                .fixedSize(horizontal: false, vertical: true)
            if let text {
                Text(text)
                    .foregroundStyle(.look(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
            content
        }
    }
}

/// A row as in Settings: between two hairlines on the page, no box (#239, D-127).
private struct Card<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            RowDivider()
            content
                .padding(.vertical, DesignScale.m)
                .labeledContentStyle(SettingsRowLabeledContent())
                .frame(maxWidth: .infinity, alignment: .leading)
            RowDivider()
        }
        .padding(.top, DesignScale.xs)
    }
}

/// The pill as you see it while dictating, still (owner's decision on #125).
private struct PillPicture: View {
    @StateObject private var model: OverlayModel = {
        let model = OverlayModel()
        for step in 0..<24 { model.meter.push(Float(0.55 + 0.4 * sin(Double(step) * 0.8))) }
        model.phase = .listening
        model.previewText = String(localized: "Hello, this is my first dictation")
        return model
    }()

    var body: some View {
        OverlayView(model: model)
            .frame(width: 460, height: 120)
            .background(StageBackdrop.gradient, in: RoundedRectangle(cornerRadius: DesignScale.groupRadius, style: .continuous))
            .allowsHitTesting(false)
            .accessibilityLabel(Text("The Murmeli pill while you dictate"))
            .uiProbe("setup.pill")
    }
}

private struct StepDots: View {
    let count: Int
    let current: Int

    var body: some View {
        HStack(spacing: DesignScale.s) {
            ForEach(0..<count, id: \.self) { index in
                Circle()
                    .fill(.look(index == current ? .accent : .fillSwitch))
                    .frame(width: 7, height: 7)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The folder step's row (#200, owner's decision): `Documents/Murmeli` is made when the step shows, so macOS asks for
/// Documents next to this explanation. Declined, the dictionary stays in Murmeli's own folder and General says so.
private struct FolderStepRow: View {
    @ObservedObject var folders: MurmeliFolderModel
    @State private var declined = false

    var body: some View {
        LabeledContent("Folder") {
            if let root = folders.root {
                Label(DictionaryPane.displayPath(of: root), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.look(.textSecondary))
            } else if folders.isMoving {
                ProgressView().controlSize(.small)
            } else if declined {
                Button("Try again") { make() }
            }
        }
        .task { if folders.root == nil { make() } }
        if declined, folders.root == nil {
            Text("Without access to Documents, your dictionary stays in Murmeli's own folder. You can choose a folder later in Settings → General.")
                .font(.look(.help)).foregroundStyle(.look(.textSecondary))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func make() {
        Task {
            // Only the folders: notes left by an earlier installation move only on a click in General.
            declined = !(await folders.use(MurmeliFolder.defaultRoot, moving: false))
            // The reason is said here, not in an alert over the assistant.
            folders.failure = nil
        }
    }
}
