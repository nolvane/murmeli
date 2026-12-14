import Foundation
import Testing
@testable import MurmeliKit

/// Rewriting rules for websites (#79, D-40).
struct WebsiteRulesTests {
    @Test func typedAddressesBecomeOneHost() {
        for input in ["https://mail.google.com/mail/u/0", "Mail.Google.com", "www.mail.google.com", " mail.google.com ",
                      "http://mail.google.com:443/?x=1", "mail.google.com/", "https://user@mail.google.com"] {
            #expect(WebsiteTemplates.host(fromInput: input) == "mail.google.com", "\(input)")
        }
    }

    @Test func internationalDomainsCompareInOneForm() {
        let typed = WebsiteTemplates.host(fromInput: "zürich.ch")
        #expect(typed != nil)
        #expect(typed == WebsiteTemplates.host(fromInput: "xn--zrich-kva.ch"))
    }

    @Test func refusesWhatIsNotAWebsite() {
        for input in ["", "   ", "mail", "mail google.com", ".com", "google.", "https://", "file:///Users/x"] {
            #expect(WebsiteTemplates.host(fromInput: input) == nil, "\(input)")
        }
    }

    @Test func readAddressesCountOnlyForTheWeb() {
        #expect(WebsiteTemplates.host(fromURL: URL(string: "https://www.Example.com/a?b")) == "example.com")
        #expect(WebsiteTemplates.host(fromURL: URL(string: "http://web.whatsapp.com/")) == "web.whatsapp.com")
        #expect(WebsiteTemplates.host(fromURL: URL(string: "file:///Users/x/a.html")) == nil)
        #expect(WebsiteTemplates.host(fromURL: URL(string: "about:blank")) == nil)
        #expect(WebsiteTemplates.host(fromURL: nil) == nil)
    }

    @Test func chromiumAddressBarTellsTheHostOnlyWhenNotBeingEdited() {
        // Chromium shows the address without its scheme and refuses nothing it doesn't show (D-40).
        #expect(AddressBar.isAddressBar(role: "AXTextField", keyShortcuts: "⌘L"))
        #expect(!AddressBar.isAddressBar(role: "AXTextField", keyShortcuts: nil))
        #expect(!AddressBar.isAddressBar(role: "AXTextArea", keyShortcuts: "⌘L"))
        #expect(AddressBar.host(value: "mail.google.com/mail/u/0", focused: false) == "mail.google.com")
        #expect(AddressBar.host(value: "https://www.example.com/a", focused: false) == "example.com")
        // Focus in the address bar: you may be typing there, so the app rule applies.
        #expect(AddressBar.host(value: "mail.google.com", focused: true) == nil)
        // Search words, browser pages and files are no website.
        for value in ["best pizza near me", "weather", "brave://settings", "chrome://newtab", "file:///Users/x/a.html", "", nil] {
            #expect(AddressBar.host(value: value, focused: false) == nil, "\(String(describing: value))")
        }
    }

    @Test func aDomainCoversItsSubdomainsAndTheMostSpecificRuleWins() {
        let rules = [WebsiteTemplate(host: "google.com", style: .informal),
                     WebsiteTemplate(host: "mail.google.com", style: .formal)]
        #expect(WebsiteTemplates.style(forHost: "mail.google.com", in: rules) == .formal)
        #expect(WebsiteTemplates.style(forHost: "docs.google.com", in: rules) == .informal)
        #expect(WebsiteTemplates.style(forHost: "google.com", in: rules) == .informal)
        #expect(WebsiteTemplates.style(forHost: "notgoogle.com", in: rules) == nil)
        #expect(WebsiteTemplates.style(forHost: "google.com.evil.ch", in: rules) == nil)
        #expect(WebsiteTemplates.style(forHost: nil, in: rules) == nil)
    }

    @Test func addingAnExistingHostChangesItsStyle() throws {
        var rules = WebsiteTemplates.adding(WebsiteTemplate(host: "web.whatsapp.com", style: .informal), to: [])
        rules = WebsiteTemplates.adding(WebsiteTemplate(host: "mail.google.com", style: .formal), to: rules)
        rules = WebsiteTemplates.adding(WebsiteTemplate(host: "web.whatsapp.com", style: .short), to: rules)
        #expect(rules.map(\.host) == ["mail.google.com", "web.whatsapp.com"])
        #expect(rules.last?.style == .short)
    }

    @Test("A new rule goes in at its place and the others keep their order, so a shown list gains one row (#198)")
    func addingInsertsWithoutReordering() throws {
        let websites = ["z.example", "a.example", "m.example"].map { WebsiteTemplate(host: $0, style: .formal) }
        let addedSite = WebsiteTemplates.adding(WebsiteTemplate(host: "b.example", style: .short), to: websites)
        #expect(addedSite.map(\.host) == ["b.example", "z.example", "a.example", "m.example"])
        let sorted = ["a.example", "m.example"].map { WebsiteTemplate(host: $0, style: .formal) }
        #expect(WebsiteTemplates.adding(WebsiteTemplate(host: "c.example", style: .formal), to: sorted).map(\.host)
                == ["a.example", "c.example", "m.example"])
        let apps = [("com.apple.mail", "Mail"), ("com.tinyspeck.slackmacgap", "Slack"), ("com.apple.Notes", "Notes")]
            .map { AppTemplate(bundleID: $0.0, appName: $0.1, style: .formal) }
        let addedApp = try #require(AppTemplates.adding(AppTemplate(bundleID: "com.apple.Pages", appName: "Pages",
                                                                    style: .formal), to: apps, ownBundleID: nil))
        #expect(addedApp.map(\.appName) == ["Mail", "Pages", "Slack", "Notes"])
    }

    @Test func savedRulesComeBack() {
        let rules = [WebsiteTemplate(host: "mail.google.com", style: .formal)]
        #expect(WebsiteTemplates.decode(WebsiteTemplates.encode(rules)) == rules)
        #expect(WebsiteTemplates.decode(nil).isEmpty)
        #expect(WebsiteTemplates.decode(Data("nonsense".utf8)).isEmpty)
    }

    // MARK: The decision

    private let apps = [AppTemplate(bundleID: "com.apple.Safari", appName: "Safari", style: .informal)]
    private let websites = [WebsiteTemplate(host: "mail.google.com", style: .formal)]

    @Test func theWebsiteRuleWinsOverTheBrowserRule() {
        #expect(RewriteDecision.style(enabled: true, modelReady: true, bundleID: "com.apple.Safari", templates: apps,
                                      ownBundleID: nil, host: "mail.google.com", websiteTemplates: websites) == .formal)
        #expect(RewriteDecision.style(enabled: true, modelReady: true, bundleID: "com.apple.Safari", templates: apps,
                                      ownBundleID: nil, host: "news.example.com", websiteTemplates: websites) == .informal)
    }

    @Test func aWebsiteRuleWorksWithoutARuleForTheBrowser() {
        #expect(RewriteDecision.style(enabled: true, modelReady: true, bundleID: "com.google.Chrome", templates: apps,
                                      ownBundleID: nil, host: "mail.google.com", websiteTemplates: websites) == .formal)
        #expect(RewriteDecision.style(enabled: true, modelReady: true, bundleID: "com.google.Chrome", templates: apps,
                                      ownBundleID: nil, host: "news.example.com", websiteTemplates: websites) == nil)
    }

    @Test func withoutAnAddressTheAppRuleApplies() {
        #expect(RewriteDecision.style(enabled: true, modelReady: true, bundleID: "com.apple.Safari", templates: apps,
                                      ownBundleID: nil, host: nil, websiteTemplates: websites) == .informal)
        #expect(RewriteDecision.style(enabled: true, modelReady: true, bundleID: "com.google.Chrome", templates: apps,
                                      ownBundleID: nil, host: nil, websiteTemplates: websites) == nil)
    }

    @Test func websiteRulesNeedTheFeatureAndTheModel() {
        #expect(RewriteDecision.style(enabled: false, modelReady: true, bundleID: "com.google.Chrome", templates: [],
                                      ownBundleID: nil, host: "mail.google.com", websiteTemplates: websites) == nil)
        #expect(RewriteDecision.style(enabled: true, modelReady: false, bundleID: "com.google.Chrome", templates: [],
                                      ownBundleID: nil, host: "mail.google.com", websiteTemplates: websites) == nil)
    }

    @Test func neverInMurmeliOrAPasswordApp() {
        #expect(RewriteDecision.style(enabled: true, modelReady: true, bundleID: "com.1password.1password", templates: [],
                                      ownBundleID: nil, host: "mail.google.com", websiteTemplates: websites) == nil)
        #expect(RewriteDecision.style(enabled: true, modelReady: true, bundleID: "ch.murmeli", templates: [],
                                      ownBundleID: "ch.murmeli", host: "mail.google.com", websiteTemplates: websites) == nil)
    }

    @Test func anotherWebsiteAfterTheKeyPressIsPastedAsDictated() {
        let safari = "com.apple.Safari"
        #expect(RewriteDecision.skip(pressedApp: safari, currentApp: safari, secureFieldFocused: false, language: "de",
                                     pressedHost: "mail.google.com", currentHost: "mail.google.com") == nil)
        #expect(RewriteDecision.skip(pressedApp: safari, currentApp: safari, secureFieldFocused: false, language: "de",
                                     pressedHost: "mail.google.com", currentHost: "news.example.com") == .otherWebsite)
        #expect(RewriteDecision.skip(pressedApp: safari, currentApp: safari, secureFieldFocused: false, language: "de",
                                     pressedHost: "mail.google.com", currentHost: nil) == nil)
        // An app rule doesn't care about the page.
        #expect(RewriteDecision.skip(pressedApp: safari, currentApp: safari, secureFieldFocused: false, language: "de",
                                     pressedHost: nil, currentHost: "news.example.com") == nil)
    }
}
