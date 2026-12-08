import Foundation

/// A rule for a website (#79, D-40): what you dictate into a page of this host, in a browser, is rewritten in
/// this style. The host covers its subdomains; the most specific rule wins (owner's decision).
public struct WebsiteTemplate: Codable, Equatable, Identifiable, Sendable {
    /// Lowercase, without `www.`, international names in their ASCII (punycode) form.
    public var host: String
    public var style: RewriteStyle
    /// As `AppTemplate.target` (#65, D-52).
    public var target: String?

    public var id: String { host }

    public init(host: String, style: RewriteStyle, target: String? = nil) {
        self.host = host
        self.style = style
        self.target = target
    }
}

/// The list of website rules, and what counts as a website. Only the host is ever kept or compared,
/// never a path, and the address of a page is never stored (D-40).
public enum WebsiteTemplates {

    /// The host of what you typed, `nil` when it isn't a website address: "https://Mail.Google.com/mail/u/0",
    /// "www.mail.google.com" and "mail.google.com" are all "mail.google.com".
    public static func host(fromInput input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return nil }
        let withScheme = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let url = URL(string: withScheme) ?? URL(string: withScheme.addingPercentEncoding(
            withAllowedCharacters: .urlFragmentAllowed) ?? "") else { return nil }
        return host(fromURL: url)
    }

    /// The host of a page's address, only for http and https.
    public static func host(fromURL url: URL?) -> String? {
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              var host = url.host(percentEncoded: false)?.lowercased(), !host.isEmpty
        else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        // One form for international names: the ASCII one the address bar sends.
        if !host.allSatisfy(\.isASCII) {
            guard let ascii = punycode(host) else { return nil }
            host = ascii
        }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, labels.allSatisfy({ !$0.isEmpty }) else { return nil }
        return host
    }

    /// The style for this host: a rule for it or for a domain it belongs to, the longest one winning.
    public static func style(forHost host: String?, in templates: [WebsiteTemplate]) -> RewriteStyle? {
        rule(forHost: host, in: templates)?.style
    }

    /// The rule of the most specific website that matches, with its target (#65, D-52).
    public static func rule(forHost host: String?, in templates: [WebsiteTemplate]) -> RewriteRule? {
        guard let host, let template = templates
            .filter({ host == $0.host || host.hasSuffix("." + $0.host) })
            .max(by: { $0.host.count < $1.host.count }) else { return nil }
        return RewriteRule(style: template.style, target: template.target)
    }

    /// The list with a rule for this host added, or its style changed when it has one.
    public static func adding(_ template: WebsiteTemplate, to templates: [WebsiteTemplate]) -> [WebsiteTemplate] {
        var result = templates
        if let index = result.firstIndex(where: { $0.host == template.host }) {
            result[index].style = template.style
        } else {
            result.append(template)
            result.sort { $0.host < $1.host }
        }
        return result
    }

    public static func decode(_ data: Data?) -> [WebsiteTemplate] {
        guard let data, let templates = try? JSONDecoder().decode([WebsiteTemplate].self, from: data) else { return [] }
        return templates
    }

    public static func encode(_ templates: [WebsiteTemplate]) -> Data {
        (try? JSONEncoder().encode(templates)) ?? Data()
    }

    /// IDNA through Foundation: a URL made from the Unicode host hands back the ASCII form.
    private static func punycode(_ host: String) -> String? {
        guard let url = NSURL(string: "https://" + host) ?? NSURL(string: "https://"
            + (host.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed) ?? "")),
              let ascii = (url as URL).host(percentEncoded: true), ascii.allSatisfy(\.isASCII), !ascii.contains("%")
        else { return nil }
        return ascii.lowercased()
    }
}

/// The address bar of a Chromium browser (Chrome, Brave, Edge): those build no page for Accessibility
/// unless a screen reader runs, and then report no focus at all, but their address bar still shows the
/// address (D-40). It is the text field with the shortcut ⌘L.
public enum AddressBar {
    public static func isAddressBar(role: String?, keyShortcuts: String?) -> Bool {
        role == "AXTextField" && keyShortcuts == "⌘L"
    }

    /// The host it shows, `nil` while it has the focus (you may be typing there) or when it shows no
    /// website (search words, a browser page, a file).
    public static func host(value: String?, focused: Bool) -> String? {
        guard !focused, let value else { return nil }
        return WebsiteTemplates.host(fromInput: value)
    }
}
