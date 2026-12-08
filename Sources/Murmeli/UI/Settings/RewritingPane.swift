import AppKit
import MurmeliKit
import SwiftUI
import Translation

/// Rewriting by app (#38, beta, off by default): the switch, the model and the apps with their style.
struct RewritingPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var model: RewriteModel
    /// Frees the model before its file is removed or the feature is turned off.
    let unloadModel: () -> Void

    @State private var confirmingDownload = false
    @State private var selection: String?
    @State private var refused: String?
    @State private var websiteSelection: String?
    @State private var addingWebsite = false
    /// Language pairs a rule needs that macOS hasn't downloaded yet (#65, D-52).
    @State private var missingLanguages: [TranslationPair] = []

    var body: some View {
        SettingsPane(innerScrolling: true) {
            Section {
                Toggle(isOn: enabled) {
                    DetailLabel(title: "Rewrite by app",
                                detail: "Rewrites dictations in the apps and websites below before pasting.",
                                beta: true, help: .rewriting)
                }
                LabeledContent("Language model") { modelStatus }
                Label("Rewriting uses about 3 GB of memory. The model is loaded when you press the shortcut in an app below or for a voice note, and freed after 10 minutes without a rewrite.",
                      systemImage: "memorychip")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                // What the 10 minutes mean for the time until the text appears (#81).
                Label("A rewrite adds about a second after you let go. After 10 minutes without a rewrite the model loads again while you speak, so the first one can take a moment longer.",
                      systemImage: "timer")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !model.hasComfortableMemory {
                    Label("This Mac has less than 16 GB of memory. Rewriting may slow it down.",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } footer: {
                Text("German, French, Italian and English are rewritten. Other languages and password fields are pasted as you dictated them, and so is a rewrite that changes a number or a name or takes too long.")
                    .settingsFootnote()
            }

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    List(selection: $selection) {
                        ForEach($settings.appTemplates) { $template in
                            StyleRow(icon: Image(nsImage: Self.icon(for: template.bundleID)), name: template.appName,
                                     style: $template.style, target: $template.target)
                                .tag(template.bundleID).background(PersistentScrollBar())
                        }
                    }
                    .dictionaryList(isEmpty: settings.appTemplates.isEmpty, emptyText: "No apps yet")
                    .onDeleteCommand(perform: removeSelected)
                    .scrollsInForm()
                    HStack(spacing: 4) {
                        Menu {
                            ForEach(Self.runningApps(excluding: settings.appTemplates), id: \.bundleID) { app in
                                Button(app.name) { add(bundleID: app.bundleID, name: app.name) }
                            }
                            if !Self.runningApps(excluding: settings.appTemplates).isEmpty { Divider() }
                            Button("Other app…", action: chooseApp)
                        } label: {
                            Image(systemName: "plus").frame(width: 16, height: 16)
                        }
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .accessibilityLabel(Text("Add"))
                        Button(action: removeSelected) { Image(systemName: "minus").frame(width: 16, height: 16) }
                            .accessibilityLabel(Text("Remove"))
                            .disabled(selection == nil)
                        Spacer()
                    }
                    .buttonStyle(.borderless)
                }
            } header: {
                SectionHeader(title: "Apps", count: settings.appTemplates.count)
            } footer: {
                Text("Formal uses the polite form of address, informal the familiar one, short keeps only the facts, developer writes terms and commands the way you type them. Password apps can't be added.")
                    .settingsFootnote()
            }

            // Website rules (#79, D-40): in a browser, the page's rule wins over the browser's.
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    List(selection: $websiteSelection) {
                        ForEach($settings.websiteTemplates) { $template in
                            StyleRow(icon: Image(systemName: "globe"), name: template.host, style: $template.style,
                                     target: $template.target)
                                .tag(template.host).background(PersistentScrollBar())
                        }
                    }
                    .dictionaryList(isEmpty: settings.websiteTemplates.isEmpty, emptyText: "No websites yet")
                    .onDeleteCommand(perform: removeSelectedWebsite)
                    .scrollsInForm()
                    .uiProbe("rewriting.websites")
                    HStack(spacing: 4) {
                        Button { addingWebsite = true } label: { Image(systemName: "plus").frame(width: 16, height: 16) }
                            .accessibilityLabel(Text("Add"))
                        Button(action: removeSelectedWebsite) { Image(systemName: "minus").frame(width: 16, height: 16) }
                            .accessibilityLabel(Text("Remove"))
                            .disabled(websiteSelection == nil)
                        Spacer()
                    }
                    .buttonStyle(.borderless)
                }
            } header: {
                SectionHeader(title: "Websites", count: settings.websiteTemplates.count)
            } footer: {
                Text("In a browser, the rule for the website you are on wins over the rule for the browser, and covers its subdomains. Murmeli reads only the website's address to pick the rule and never keeps it.")
                    .settingsFootnote()
            }

            // Translation (#65, D-52): Apple's translation after rewriting, with the language packs macOS keeps.
            Section {
                if AppleTranslator.isAvailable {
                    Label("Pick a language next to a style, and dictations there are translated into it after rewriting. A translation that changes a number, a name, a warning or a condition is pasted untranslated.",
                          systemImage: "character.bubble")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if #available(macOS 26, *), !missingLanguages.isEmpty {
                        TranslationDownload(pairs: missingLanguages) { refreshMissingLanguages() }
                    }
                } else {
                    Label("Translating into another language needs macOS 26 or later.", systemImage: "character.bubble")
                        .foregroundStyle(.secondary)
                        .uiProbe("rewriting.translationUnavailable")
                }
            } header: {
                Text("Translation")
            } footer: {
                Text("The translation runs on this Mac with languages macOS downloads once. Nothing is sent anywhere.")
                    .settingsFootnote()
            }
            .task(id: [usedTargets.sorted(), settings.spokenLanguages]) { refreshMissingLanguages() }

            // Voice notes (#85, D-42): a style of their own, and the title written by the model.
            Section {
                HStack(spacing: 8) {
                    Image(systemName: "note.text")
                        .frame(width: 18, height: 18)
                    Text("Voice notes")
                    Spacer(minLength: 4)
                    Picker("Style", selection: $settings.noteStyle) {
                        Text("As spoken").tag(RewriteStyle?.none)
                        ForEach(RewriteStyle.allCases, id: \.self) { style in
                            Text(style.title).tag(RewriteStyle?.some(style))
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .uiProbe("rewriting.notes")
                }
            } footer: {
                Text("While rewriting is on, the model also writes a short title for each note, loaded while you speak it. Notes in other languages, and titles that fail the check, keep the first words.")
                    .settingsFootnote()
            }
        }
        .sheet(isPresented: $addingWebsite) {
            WebsiteEditor { host in
                settings.websiteTemplates = WebsiteTemplates.adding(WebsiteTemplate(host: host, style: .formal),
                                                                    to: settings.websiteTemplates)
                websiteSelection = host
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
        .alert("This app can't be added", isPresented: Binding(get: { refused != nil }, set: { if !$0 { refused = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Murmeli never rewrites in itself or in password apps.")
        }
        .onAppear { model.checkFile() }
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
            HStack {
                Text("Not downloaded").foregroundStyle(.secondary)
                Button("Download…") { confirmingDownload = true }
            }
            .uiProbe("rewriting.modelAbsent")
        case .downloading(let fraction):
            HStack {
                ProgressView(value: fraction).frame(width: 120)
                Text(fraction, format: .percent.precision(.fractionLength(0)))
                    .foregroundStyle(.secondary).monospacedDigit()
                Button("Cancel") { model.cancelDownload() }
            }
        case .verifying:
            HStack {
                ProgressView().controlSize(.small)
                Text("Checking…").foregroundStyle(.secondary)
            }
        case .ready:
            HStack {
                Text("Qwen3.5 4B, \(Self.size(model.file.size))").foregroundStyle(.secondary)
                Button("Remove") {
                    unloadModel()
                    settings.rewriteByApp = false
                    model.remove()
                }
            }
        case .failed:
            HStack {
                Text("Download failed").foregroundStyle(.secondary)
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
        selection = bundleID
    }

    private func removeSelectedWebsite() {
        guard let websiteSelection else { return }
        settings.websiteTemplates.removeAll { $0.host == websiteSelection }
        self.websiteSelection = nil
    }

    private func removeSelected() {
        guard let selection else { return }
        settings.appTemplates.removeAll { $0.bundleID == selection }
        self.selection = nil
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = false
        panel.prompt = String(localized: "Add")
        guard panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url),
              let bundleID = bundle.bundleIdentifier else { return }
        let displayName = FileManager.default.displayName(atPath: url.path)
        let name = displayName.hasSuffix(".app") ? (displayName as NSString).deletingPathExtension : displayName
        add(bundleID: bundleID, name: name)
    }

    /// Apps with a window that are running now and could get a rule.
    private static func runningApps(excluding templates: [AppTemplate]) -> [(bundleID: String, name: String)] {
        let taken = Set(templates.map(\.bundleID))
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> (bundleID: String, name: String)? in
                guard let id = app.bundleIdentifier, let name = app.localizedName, !taken.contains(id),
                      AppTemplates.mayRewrite(bundleID: id, ownBundleID: Bundle.main.bundleIdentifier),
                      seen.insert(id).inserted else { return nil }
                return (id, name)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The targets the rules use.
    private var usedTargets: Set<String> {
        Set((settings.appTemplates.map(\.target) + settings.websiteTemplates.map(\.target)).compactMap { $0 })
    }

    /// Your languages that can be translated, or all of them when Murmeli detects any language (none set).
    private var translationSources: [String] {
        guard !settings.spokenLanguages.isEmpty else { return TranslateFlow.sources }
        let spoken = Set(settings.spokenLanguages.map(SpeechLanguages.baseCode))
        return TranslateFlow.sources.filter(spoken.contains)
    }

    private func refreshMissingLanguages() {
        let targets = usedTargets.filter(TranslateFlow.targets.contains).sorted(), sources = translationSources
        Task {
            var missing: [TranslationPair] = []
            for target in targets {
                for source in await AppleTranslator.missing(sources: sources, target: target) {
                    missing.append(TranslationPair(source: source, target: target))
                }
            }
            missingLanguages = missing
        }
    }

    static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// One app or website with its style, and the language to translate into where macOS can (#65, D-52).
private struct StyleRow: View {
    let icon: Image
    let name: String
    @Binding var style: RewriteStyle
    @Binding var target: String?

    var body: some View {
        HStack(spacing: 8) {
            icon
                .resizable()
                .scaledToFit()
                .frame(width: 18, height: 18)
            Text(verbatim: name)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            Picker("Style", selection: $style) {
                ForEach(RewriteStyle.allCases, id: \.self) { style in
                    Text(style.title).tag(style)
                }
            }
            .labelsHidden()
            .frame(width: Self.styleWidth)
            if AppleTranslator.isAvailable {
                Picker("Language", selection: $target) {
                    Text("As dictated").tag(String?.none)
                    ForEach(TranslateFlow.targets, id: \.self) { language in
                        Text(verbatim: TranslationPair.name(language)).tag(String?.some(language))
                    }
                }
                .labelsHidden()
                .frame(width: Self.languageWidth)
                .uiProbe("rewriting.language", item: name)
            }
        }
    }

    private static let languageWidth: CGFloat = {
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.addItems(withTitles: [String(localized: "As dictated")] + TranslateFlow.targets.map(TranslationPair.name))
        popup.sizeToFit()
        return popup.frame.width.rounded(.up)
    }()

    /// As wide as the popup needs for the longest style name: the list's cells don't keep a popup's own width,
    /// so after removing an app a row could show only "F" (#55). The same width in every row keeps them lined up.
    private static let styleWidth: CGFloat = {
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.addItems(withTitles: RewriteStyle.allCases.map(\.title))
        popup.sizeToFit()
        return popup.frame.width.rounded(.up)
    }()
}

/// The sheet that adds a website rule (#79): the address as you would type or paste it.
private struct WebsiteEditor: View {
    let add: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var refused = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add a website").font(.headline)
            Form {
                TextField("Address", text: $address, prompt: Text(verbatim: "mail.google.com"))
                    .onSubmit(submit)
            }
            .formStyle(.columns)
            if refused {
                Text("This isn't a website address. Type it as in the address bar, for example mail.google.com.")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add", action: submit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    private func submit() {
        guard let host = WebsiteTemplates.host(fromInput: address) else {
            refused = true
            return
        }
        add(host)
        dismiss()
    }
}

extension RewritingPane {
    private static func icon(for bundleID: String) -> NSImage {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return NSWorkspace.shared.icon(for: .application)
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}

/// A language pair to translate (#65, D-52).
struct TranslationPair: Hashable {
    let source: String
    let target: String

    /// The language's name in the app's language: "English", "Englisch".
    static func name(_ code: String) -> String {
        let name = Locale.current.localizedString(forLanguageCode: code) ?? code
        return name.prefix(1).uppercased() + name.dropFirst()
    }
}

/// Asks macOS to download the language pairs a rule needs, one system confirmation each (#65, D-52), so no one
/// has to find them in System Settings.
@available(macOS 26, *)
private struct TranslationDownload: View {
    let pairs: [TranslationPair]
    let done: () -> Void
    @State private var configuration: TranslationSession.Configuration?
    @State private var queue: [TranslationPair] = []

    var body: some View {
        LabeledContent {
            Button("Download…") {
                queue = pairs
                next()
            }
            .disabled(configuration != nil)
            .uiProbe("rewriting.translationDownload")
        } label: {
            DetailLabel(title: "Languages to download",
                        detail: LocalizedStringKey(pairs.map { "\(TranslationPair.name($0.source)) → \(TranslationPair.name($0.target))" }
                            .joined(separator: ", ")))
        }
        .translationTask(configuration) { session in
            try? await session.prepareTranslation()
            await MainActor.run { next() }
        }
    }

    private func next() {
        guard !queue.isEmpty else {
            configuration = nil
            done()
            return
        }
        let pair = queue.removeFirst()
        configuration = TranslationSession.Configuration(source: Locale.Language(identifier: pair.source),
                                                         target: Locale.Language(identifier: pair.target))
    }
}
