import AppKit
import MurmeliKit
import SwiftUI

/// Rewriting by app (#38, beta, off by default): the switch, the model and the apps with their style.
struct RewritingPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var model: RewriteModel
    /// Frees the model before its file is removed or the feature is turned off.
    let unloadModel: () -> Void

    @State private var confirmingDownload = false
    @State private var confirmingRemoval = false
    @State private var refused: String?
    /// The address typed into the new website row, or nil when there is none (#198: added in place, no sheet).
    @State private var newWebsite: String?
    @State private var websiteError: LocalizedStringKey?
    @ObservedObject private var websiteIcons = WebsiteIcons.shared
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var newWebsiteFocused: Bool
    /// The entry just added, whose row comes into view.
    @State private var added: String?
    /// What Add app offers.
    @State private var installed: [InstalledApp] = []

    @Environment(\.undoMessages) private var undo

    var body: some View {
        SettingsPane {
            Section {
                Toggle(isOn: enabled) {
                    DetailLabel(title: "Rewrite by app",
                                detail: "Changes the style of a dictation before it is pasted, on this Mac.",
                                beta: true, help: .rewriting)
                }
                .settingsItem(.rewriteByApp)
                LabeledContent {
                    modelStatus
                } label: {
                    DetailLabel(title: "Language model",
                                detail: "Qwen3.5 4B, \(Self.size(model.file.size)). Uses about 3 GB of memory while you rewrite.")
                }
                .settingsItem(.languageModel)
                if !model.hasComfortableMemory {
                    Label("This Mac has less than 16 GB of memory. Rewriting may slow it down.",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.look(.textSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section {
                ListTable(title: "App", valueTitle: "Style", isEmpty: settings.appTemplates.isEmpty,
                          emptyText: "No apps yet. Dictations into an app you add are rewritten in its style.") {
                    ForEach($settings.appTemplates) { $template in
                        ListRow(icon: Image(nsImage: AppIcons.icon(for: template.bundleID)), name: template.appName,
                                reveals: added == template.bundleID, remove: { remove(app: template.bundleID) }) {
                            StylePicker(style: $template.style)
                        }
                    }
                }
                .disabled(!settings.rewriteByApp)
                .uiProbe("rewriting.apps")
            } header: {
                ListHeading("Apps", .appStyles) {
                    Menu("Add app") {
                        ForEach(addable, id: \.bundleID) { app in
                            Button(app.name) { add(bundleID: app.bundleID, name: app.name) }
                        }
                        if !addable.isEmpty { Divider() }
                        Button("Other app…", action: chooseApp)
                    }
                    .lookMenu()
                    .disabled(!settings.rewriteByApp)
                }
                .settingsItem(.appRules)
            }

            // Website rules (#79, D-40): in a browser, the page's rule wins over the browser's.
            Section {
                ListTable(title: "Website", valueTitle: "Style", isEmpty: settings.websiteTemplates.isEmpty && newWebsite == nil,
                          emptyText: "No websites yet. A website's style wins over the browser's.") {
                    ForEach($settings.websiteTemplates) { $template in
                        // The site's own icon once it is loaded, the globe until then and without one (#237, D-123).
                        let icon = websiteIcons.image(for: template.host, dark: colorScheme == .dark)
                        ListRow(icon: icon.map { Image(nsImage: $0) } ?? Image(systemName: "globe"), name: template.host,
                                reveals: added == template.host, remove: { remove(website: template.host) }) {
                            StylePicker(style: $template.style)
                        }
                        .uiProbeValue("rewriting.websiteIcon.\(template.host)", value: icon == nil ? "globe" : "site")
                    }
                    if newWebsite != nil { newWebsiteRow }
                }
                .disabled(!settings.rewriteByApp)
                .uiProbe("rewriting.websites")
                // Icons of new rules, rules from before and rules from another Mac, loaded while rewriting is on; a removed
                // rule's icon is deleted (an Undo loads it again).
                .task(id: WebsiteIconRequest(hosts: settings.websiteTemplates.map(\.host), online: settings.rewriteByApp)) {
                    let hosts = settings.websiteTemplates.map(\.host)
                    websiteIcons.prune(keeping: hosts)
                    await websiteIcons.show(hosts, mayLoad: settings.rewriteByApp)
                }
            } header: {
                ListHeading("Websites", .websites) {
                    Button("Add website", action: startAddingWebsite)
                        .disabled(!settings.rewriteByApp)
                }
                .settingsItem(.websiteRules)
            }

            // Voice notes (#85, D-42): a style of their own, and the title written by the model.
            Section {
                LabeledContent("Style") {
                    LookPopUp(String(localized: "Style"), selection: $settings.noteStyle, groups: [
                        [.init(String(localized: "As spoken"), RewriteStyle?.none)],
                        RewriteStyle.allCases.map { .init($0.title, RewriteStyle?.some($0)) },
                    ])
                    .uiProbe("rewriting.notes")
                }
                .disabled(!settings.rewriteByApp)
                .settingsItem(.noteStyle)
            } header: {
                HeadingWithHelp("Voice notes", .voiceNotes)
            }
        }
        .alert("Download the language model?", isPresented: $confirmingDownload) {
            Button("Download \(Self.size(model.file.size))") {
                settings.rewriteByApp = true
                model.download()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Rewriting needs a language model of \(Self.size(model.file.size)) from Hugging Face. It stays on your Mac and uses about 3 GB of memory while you dictate into an app below.")
        }
        // The only way back from here is a new download, so it asks first (#215, AC8).
        .alert("Remove the language model?", isPresented: $confirmingRemoval) {
            Button("Remove", role: .destructive) {
                unloadModel()
                settings.rewriteByApp = false
                model.remove()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its file (\(Self.size(model.file.size))) is deleted from Murmeli's own folder on this Mac, and rewriting is turned off. To use it again, download it again.")
        }
        .alert("This app can't be added", isPresented: Binding(get: { refused != nil }, set: { if !$0 { refused = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Murmeli never rewrites in itself or in password apps.")
        }
        .onAppear {
            model.checkFile()
            // The UI checks take the pane's own add steps (#198).
            if UIProbe.isRecording {
                RewritingPaneHooks.addApp = { add(bundleID: $0, name: $1) }
                RewritingPaneHooks.addWebsite = { startAddingWebsite() }
            }
        }
        .task { installed = await InstalledApps.load() }
        // A website row left unsaved doesn't wait for you on the next visit.
        .onDisappear { dropNewWebsite() }
    }

    /// The new website's row: its address field, focused; Return saves, Esc drops it (#198, AC23).
    private var newWebsiteRow: some View {
        VStack(spacing: 0) {
            RowDivider()
            VStack(alignment: .leading, spacing: DesignScale.xs) {
                HStack(spacing: DesignScale.m) {
                    Image(systemName: "globe").resizable().scaledToFit()
                        .frame(width: ListMeasure.icon, height: ListMeasure.icon).accessibilityHidden(true)
                    TextField("Address", text: Binding(get: { newWebsite ?? "" }, set: { newWebsite = $0; websiteError = nil }),
                              prompt: Text(verbatim: "mail.google.com"))
                        .labelsHidden()
                        .lookField()
                        .focused($newWebsiteFocused)
                        .onSubmit(commitWebsite)
                        .onExitCommand(perform: dropNewWebsite)
                        .uiProbe("rewriting.newWebsite")
                }
                if let websiteError {
                    HelpLine(websiteError, isError: true)
                        .padding(.leading, ListMeasure.icon + DesignScale.m)
                        .uiProbe("rewriting.websiteError")
                }
            }
            .padding(.horizontal, DesignScale.m)
            .padding(.vertical, DesignScale.s)
        }
        .background(RowReveal(reveals: true))
        .onAppear { DispatchQueue.main.async { newWebsiteFocused = true } }
    }

    private func startAddingWebsite() {
        websiteError = nil
        if newWebsite == nil { newWebsite = "" }
        newWebsiteFocused = true
    }

    private func commitWebsite() {
        // Return in the empty field drops the row, as Esc does.
        if (newWebsite ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
            dropNewWebsite()
            return
        }
        guard let host = WebsiteTemplates.host(fromInput: newWebsite ?? "") else {
            refuse("This isn't a website address. Type it as in the address bar, for example mail.google.com.")
            return
        }
        if settings.websiteTemplates.contains(where: { $0.host == host }) {
            refuse("This website already has a rule.")
            return
        }
        dropNewWebsite()
        settings.websiteTemplates = WebsiteTemplates.adding(WebsiteTemplate(host: host, style: .formal), to: settings.websiteTemplates)
        added = host
    }

    /// Says why under the field and keeps what was typed, with the cursor in it.
    private func refuse(_ reason: LocalizedStringKey) {
        websiteError = reason
        DispatchQueue.main.async { newWebsiteFocused = true }
    }

    private func dropNewWebsite() {
        newWebsite = nil
        websiteError = nil
    }

    /// Turning it on without the model asks before downloading it; turning it off frees the memory.
    private var enabled: Binding<Bool> {
        Binding {
            settings.rewriteByApp
        } set: { on in
            if on, model.state == .absent || model.state == .failed {
                confirmingDownload = true
            } else {
                settings.rewriteByApp = on
                if !on { unloadModel() }
            }
        }
    }

    @ViewBuilder
    private var modelStatus: some View {
        switch model.state {
        case .absent:
            Button("Download…") { confirmingDownload = true }
            .uiProbe("rewriting.modelAbsent")
        case .downloading(let fraction):
            HStack {
                ProgressView(value: fraction).frame(width: 120)
                Text(fraction, format: .percent.precision(.fractionLength(0)))
                    .foregroundStyle(.look(.textSecondary)).monospacedDigit()
                Button("Cancel") { model.cancelDownload() }
            }
        case .verifying:
            HStack {
                ProgressView().controlSize(.small)
                Text("Checking…").foregroundStyle(.look(.textSecondary))
            }
        case .ready:
            HStack(spacing: DesignScale.s) {
                DoneLabel("Ready").uiProbe("rewriting.modelReady")
                Menu {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([model.url]) }
                    Divider()
                    Button("Remove model…", role: .destructive) { confirmingRemoval = true }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .lookMenu(.symbol)
                .accessibilityLabel(Text("More for the language model"))
            }
        case .failed:
            HStack(spacing: DesignScale.s) {
                Text("Download failed").foregroundStyle(.look(.danger))
                Button("Try again") { model.download() }
            }
        }
    }

    private func add(bundleID: String, name: String) {
        let template = AppTemplate(bundleID: bundleID, appName: name, style: .formal)
        guard let templates = AppTemplates.adding(template, to: settings.appTemplates,
                                                  ownBundleID: Bundle.main.bundleIdentifier) else {
            refused = name
            return
        }
        settings.appTemplates = templates
        added = bundleID
    }

    /// Removes an app's style, with Undo (#216, D-114): it comes back with its style, to its place.
    private func remove(app bundleID: String) {
        guard let removal = ListRemoval(from: &settings.appTemplates, where: { $0.bundleID == bundleID }) else { return }
        undo?.deleted(String(localized: "“\(removal.element.appName)” removed"),
                      undo: { removal.restore(into: &settings.appTemplates) { $0.bundleID == bundleID } },
                      redo: { remove(app: bundleID) })
    }

    private func remove(website host: String) {
        guard let removal = ListRemoval(from: &settings.websiteTemplates, where: { $0.host == host }) else { return }
        undo?.deleted(String(localized: "“\(host)” removed"),
                      undo: { removal.restore(into: &settings.websiteTemplates) { $0.host == host } },
                      redo: { remove(website: host) })
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = false
        panel.prompt = String(localized: "Add")
        guard panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url),
              let bundleID = bundle.bundleIdentifier else { return }
        add(bundleID: bundleID, name: InstalledApps.name(at: url))
    }

    /// The apps that have no rule yet.
    private var addable: [InstalledApp] {
        let taken = Set(settings.appTemplates.map(\.bundleID))
        return installed.filter { !taken.contains($0.bundleID) }
    }

    static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// A rule's style.
private struct StylePicker: View {
    @Binding var style: RewriteStyle

    var body: some View {
        LookPopUp(String(localized: "Style"), selection: $style, choices: RewriteStyle.allCases.map { .init($0.title, $0) },
                  width: Self.width)
    }

    /// As wide as the longest style name needs, the same in every row, so they line up and none is cut (#55).
    private static let width = LookPopUpFace.width(for: RewriteStyle.allCases.map(\.title))
}

/// The pane's add steps for the UI checks, set only while a check records (#198).
@MainActor
enum RewritingPaneHooks {
    static var addApp: ((String, String) -> Void)?
    static var addWebsite: (() -> Void)?
}

/// What the website icons are loaded for: the rules' sites, and whether rewriting is on (#237).
private struct WebsiteIconRequest: Equatable {
    let hosts: [String]
    let online: Bool
}
