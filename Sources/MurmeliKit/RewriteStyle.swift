import Foundation

/// A style a dictation can be rewritten in (#38, D-30): the three tested in the model test (D-29), and the
/// developer style (#80, D-47), tested in its own model test.
public enum RewriteStyle: String, Codable, CaseIterable, Sendable {
    case formal
    case informal
    case short
    /// Wording as dictated; technical terms, commands, paths and spoken symbols as developers type them.
    case developer
}

/// A rule: what you dictate into this app is rewritten in this style before it is pasted.
public struct AppTemplate: Codable, Equatable, Identifiable, Sendable {
    /// Rules key on the bundle identifier; the name changes with the app's language.
    public var bundleID: String
    /// The app's name when the rule was made, shown in Settings.
    public var appName: String
    public var style: RewriteStyle
    /// The language the dictation is translated into after rewriting (#65, D-52), `nil` for as dictated. A plain
    /// string, so a value an older version doesn't know reads as none instead of dropping every rule.
    public var target: String?

    public var id: String { bundleID }

    public init(bundleID: String, appName: String, style: RewriteStyle, target: String? = nil) {
        self.bundleID = bundleID
        self.appName = appName
        self.style = style
        self.target = target
    }
}

/// What a rule asks for: the style, and the language to translate into (#65, D-52), `nil` for as dictated.
public struct RewriteRule: Equatable, Sendable {
    public var style: RewriteStyle
    public var target: String?

    /// A target that isn't offered (unknown, or from a newer version) reads as none.
    public init(style: RewriteStyle, target: String? = nil) {
        self.style = style
        self.target = target.flatMap { TranslateFlow.targets.contains($0) ? $0 : nil }
    }
}

/// The list of rules and which apps may have one.
public enum AppTemplates {

    /// Never Murmeli itself or a password app (owner's decision B on #38): a password never needs rewriting.
    public static func mayRewrite(bundleID: String?, ownBundleID: String?) -> Bool {
        guard let bundleID, !bundleID.isEmpty else { return false }
        return ScreenTextPolicy.mayRead(bundleID: bundleID, ownBundleID: ownBundleID)
    }

    /// The style for the app you dictate into, `nil` without a rule or for an app that may not have one.
    public static func style(for bundleID: String?, in templates: [AppTemplate], ownBundleID: String?) -> RewriteStyle? {
        rule(for: bundleID, in: templates, ownBundleID: ownBundleID)?.style
    }

    /// The rule for the app you dictate into, `nil` without one or for an app that may not have one.
    public static func rule(for bundleID: String?, in templates: [AppTemplate], ownBundleID: String?) -> RewriteRule? {
        guard mayRewrite(bundleID: bundleID, ownBundleID: ownBundleID),
              let template = templates.first(where: { $0.bundleID == bundleID }) else { return nil }
        return RewriteRule(style: template.style, target: template.target)
    }

    /// The list with a rule for this app added, or its style changed when it has one; `nil` when the app
    /// may not have a rule.
    public static func adding(_ template: AppTemplate, to templates: [AppTemplate], ownBundleID: String?) -> [AppTemplate]? {
        guard mayRewrite(bundleID: template.bundleID, ownBundleID: ownBundleID) else { return nil }
        var result = templates
        if let index = result.firstIndex(where: { $0.bundleID == template.bundleID }) {
            result[index].style = template.style
        } else {
            result.append(template)
            result.sort { $0.appName.localizedStandardCompare($1.appName) == .orderedAscending }
        }
        return result
    }

    public static func decode(_ data: Data?) -> [AppTemplate] {
        guard let data, let templates = try? JSONDecoder().decode([AppTemplate].self, from: data) else { return [] }
        return templates
    }

    public static func encode(_ templates: [AppTemplate]) -> Data {
        (try? JSONEncoder().encode(templates)) ?? Data()
    }
}

/// Whether a dictation is rewritten (#38, D-30). Apps without a rule take today's path, with no model call.
public enum RewriteDecision {

    /// At the key press: the style when the feature is on, the model is ready and the front app has a rule.
    /// In a browser, `host` is the page's host (D-40): a website rule for it wins over the browser's app rule.
    /// The caller passes a host only for browsers, so a website rule never applies in another app.
    public static func style(enabled: Bool, modelReady: Bool, bundleID: String?, templates: [AppTemplate],
                             ownBundleID: String?, host: String? = nil,
                             websiteTemplates: [WebsiteTemplate] = []) -> RewriteStyle? {
        rule(enabled: enabled, modelReady: modelReady, bundleID: bundleID, templates: templates,
             ownBundleID: ownBundleID, host: host, websiteTemplates: websiteTemplates)?.style
    }

    /// The same decision with the rule's target language (#65, D-52): a website rule wins with its target too.
    public static func rule(enabled: Bool, modelReady: Bool, bundleID: String?, templates: [AppTemplate],
                            ownBundleID: String?, host: String? = nil,
                            websiteTemplates: [WebsiteTemplate] = []) -> RewriteRule? {
        guard enabled, modelReady, AppTemplates.mayRewrite(bundleID: bundleID, ownBundleID: ownBundleID) else { return nil }
        return WebsiteTemplates.rule(forHost: host, in: websiteTemplates)
            ?? AppTemplates.rule(for: bundleID, in: templates, ownBundleID: ownBundleID)
    }

    public enum Skip: Equatable, Sendable {
        /// Another app is in front now than at the key press: its rule doesn't apply.
        case otherApp
        /// Another website is in front now than at the key press, in a browser where website rules apply (D-40).
        case otherWebsite
        /// A password field has the focus, or that can't be told.
        case secureField
        /// No worked examples for the language.
        case unsupportedLanguage
    }

    /// After the transcript: why a dictation with a rule is still pasted as it was, `nil` to rewrite it.
    /// `pressedHost` is the page's host at the key press, read only in a browser while website rules exist
    /// (D-40); `nil` otherwise. Then another website read after it pastes the dictation as dictated; a page
    /// that can't be read then (focus in the address bar) doesn't count as another one.
    public static func skip(pressedApp: String?, currentApp: String?, secureFieldFocused: Bool,
                            language: String?, pressedHost: String? = nil, currentHost: String? = nil) -> Skip? {
        if pressedApp != currentApp { return .otherApp }
        if let pressedHost, let currentHost, pressedHost != currentHost { return .otherWebsite }
        if secureFieldFocused { return .secureField }
        if !RewritePrompt.supports(language) { return .unsupportedLanguage }
        return nil
    }
}
