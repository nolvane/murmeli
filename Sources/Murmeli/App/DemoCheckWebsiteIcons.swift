#if MURMELI_TOOLS
import AppKit
import MurmeliKit
import SwiftUI

extension DemoCheck {
    /// Website icons in Settings → Rewriting (#237, D-123), with a stand-in loader, so nothing goes online: a site's icon in
    /// its row, the globe without one, no load for local names or IP addresses or while rewriting is off, once per site, kept
    /// on the Mac across a new start, deleted with its rule; the real loader's session sends no cookies and keeps nothing.
    static func checkWebsiteIcons(settings: AppSettings, makePane: @escaping (SettingsWindowController.Pane) -> AnyView) async {
        let icons = WebsiteIcons.shared
        // AC10: the checks never go online for an icon.
        if icons.loader != nil { fail("settings", "website icons", "the real loader is set in demo check") }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("murmeli-website-icons-\(UUID().uuidString)", isDirectory: true)
        let keptFolder = icons.folder
        let keptRules = settings.websiteTemplates, wasOn = settings.rewriteByApp
        var asked: [String] = []
        let red = Self.squarePNG(.systemRed, side: 1_000)
        icons.folder = folder
        let black = Self.markPNG(.black)
        var slowStarted = false
        icons.loader = { host in
            asked.append(host)
            if host.hasPrefix("slow") {
                slowStarted = true
                try? await Task.sleep(nanoseconds: 600_000_000)
                // As a real load does: cut off, it brings nothing.
                if Task.isCancelled { return nil }
            }
            if host.hasPrefix("dark") { return WebsiteIconLoader.png(from: black) }
            return host.hasPrefix("noicon") ? nil : WebsiteIconLoader.png(from: red)
        }
        defer {
            icons.loader = nil
            icons.folder = keptFolder
            settings.websiteTemplates = keptRules
            settings.rewriteByApp = wasOn
            try? FileManager.default.removeItem(at: folder)
        }
        func shown(_ host: String) -> String? { UIProbe.values["rewriting.websiteIcon.\(host)"] }
        func rules(_ hosts: [String]) -> [WebsiteTemplate] { hosts.map { WebsiteTemplate(host: $0, style: .formal) } }

        // Rewriting off: rules from before, or from another Mac, show the globe and nothing is loaded (AC4, AC10).
        settings.rewriteByApp = false
        settings.websiteTemplates = rules(["example.com", "noicon.example.com", "printer.local", "10.0.0.1"])
        let controller = SettingsWindowController(makePane: makePane)
        DemoMode.keepAlive.append(controller)
        UIProbe.reset()
        controller.show(.rewriting, activating: false)
        await pause(0.8)
        if !asked.isEmpty { fail("settings", "website icons", "loaded with rewriting off: \(asked)") }
        if shown("example.com") != "globe" { fail("settings", "website icons", "off: example.com shows \(shown("example.com") ?? "nothing")") }

        // On: the site's icon in its row, the globe for a site without one, nothing asked for local names (AC1, AC2, AC5).
        settings.rewriteByApp = true
        _ = await waitUntil { shown("example.com") == "site" }
        await pause(0.3)
        if shown("example.com") != "site" { fail("settings", "website icons", "example.com shows \(shown("example.com") ?? "nothing")") }
        if shown("noicon.example.com") != "globe" { fail("settings", "website icons", "a site without an icon shows \(shown("noicon.example.com") ?? "nothing")") }
        for host in ["printer.local", "10.0.0.1"] where shown(host) != "globe" {
            fail("settings", "website icons", "\(host) shows \(shown(host) ?? "nothing")")
        }
        if asked.sorted() != ["example.com", "noicon.example.com"] { fail("settings", "website icons", "asked for \(asked)") }
        if !FileManager.default.fileExists(atPath: WebsiteIcons.file(for: "example.com", in: folder).path) {
            fail("settings", "website icons", "the icon is not kept")
        }
        if let image = icons.icons["example.com"]?.image, image.size.width > 64 || image.size.height > 64 {
            fail("settings", "website icons", "a 1,000 px icon is kept at \(image.size)")
        }

        // A new rule loads its icon at once; the page shown again, or a new start, asks nothing again (AC3, AC7).
        settings.websiteTemplates = WebsiteTemplates.adding(WebsiteTemplate(host: "example.org", style: .short),
                                                            to: settings.websiteTemplates)
        _ = await waitUntil { shown("example.org") == "site" }
        if shown("example.org") != "site" { fail("settings", "website icons", "a new rule shows \(shown("example.org") ?? "nothing")") }
        controller.window?.close()
        await pause(0.3)
        controller.show(.rewriting, activating: false)
        await pause(0.6)
        let restarted = WebsiteIcons(folder: folder)
        await restarted.show(["example.com"], mayLoad: false)
        if restarted.icons["example.com"] == nil { fail("settings", "website icons", "not kept for a new start") }
        if asked.sorted() != ["example.com", "example.org", "noicon.example.com"] {
            fail("settings", "website icons", "asked again: \(asked)")
        }

        // Removing a rule deletes its icon; an Undo loads it again (AC7).
        settings.websiteTemplates.removeAll { $0.host == "example.org" }
        _ = await waitUntil {
            !FileManager.default.fileExists(atPath: WebsiteIcons.file(for: "example.org", in: folder).path)
        }
        if FileManager.default.fileExists(atPath: WebsiteIcons.file(for: "example.org", in: folder).path) {
            fail("settings", "website icons", "a removed rule's icon is kept")
        }
        if !FileManager.default.fileExists(atPath: WebsiteIcons.file(for: "example.com", in: folder).path) {
            fail("settings", "website icons", "a kept rule's icon was deleted")
        }
        settings.websiteTemplates = WebsiteTemplates.adding(WebsiteTemplate(host: "example.org", style: .short),
                                                            to: settings.websiteTemplates)
        _ = await waitUntil { shown("example.org") == "site" }
        if shown("example.org") != "site" { fail("settings", "website icons", "after Undo example.org shows \(shown("example.org") ?? "nothing")") }
        controller.window?.close()

        // A load isn't cut off by a new rule or by leaving the page: both sites get their icons (the queue is the icons' own).
        slowStarted = false
        settings.websiteTemplates = WebsiteTemplates.adding(WebsiteTemplate(host: "slow.example.com", style: .short),
                                                            to: settings.websiteTemplates)
        _ = await waitUntil { slowStarted }
        settings.websiteTemplates = WebsiteTemplates.adding(WebsiteTemplate(host: "next.example.com", style: .short),
                                                            to: settings.websiteTemplates)
        controller.window?.close()
        _ = await waitUntil(timeout: 4) { icons.icons["slow.example.com"] != nil && icons.icons["next.example.com"] != nil }
        if icons.icons["slow.example.com"] == nil || icons.icons["next.example.com"] == nil {
            fail("settings", "website icons", "a load was cut off: slow \(icons.icons["slow.example.com"] != nil), next \(icons.icons["next.example.com"] != nil)")
        }

        // Turning rewriting off empties the queue: a site still waiting is not asked.
        controller.show(.rewriting, activating: false)
        await pause(0.5)
        slowStarted = false
        settings.websiteTemplates += [WebsiteTemplate(host: "slow2.example.com", style: .short),
                                      WebsiteTemplate(host: "after.example.com", style: .short)]
        _ = await waitUntil { slowStarted }
        settings.rewriteByApp = false
        await pause(1.2)
        if asked.contains("after.example.com") { fail("settings", "website icons", "a site was asked after rewriting was turned off") }
        controller.window?.close()
        settings.rewriteByApp = true

        // A dark mark on clear room gets a light plate on a dark ground, a light one a dark plate on a light ground (AC12).
        settings.websiteTemplates = WebsiteTemplates.adding(WebsiteTemplate(host: "dark.example.com", style: .short),
                                                            to: settings.websiteTemplates)
        await icons.show(settings.websiteTemplates.map(\.host), mayLoad: true)
        _ = await waitUntil { icons.icons["dark.example.com"] != nil }
        if let raw = icons.icons["dark.example.com"] {
            if raw.tone != .dark { fail("settings", "website icons", "a black mark on clear reads as \(raw.tone)") }
            if icons.image(for: "dark.example.com", dark: true) === raw.image {
                fail("settings", "website icons", "a black mark has no plate on a dark ground")
            }
            if icons.image(for: "dark.example.com", dark: false) !== raw.image {
                fail("settings", "website icons", "a black mark has a plate on a light ground")
            }
        } else {
            fail("settings", "website icons", "the dark icon was not loaded")
        }
        if let filled = icons.icons["example.com"], icons.image(for: "example.com", dark: true) !== filled.image {
            fail("settings", "website icons", "a filled icon got a plate")
        }

        // What isn't an allowed picture is no icon, and a file claiming a huge picture isn't decoded (AC2, AC8).
        if WebsiteIconLoader.png(from: Data("<html>not an icon</html>".utf8)) != nil {
            fail("settings", "website icons", "text was taken for an icon")
        }
        if WebsiteIconLoader.png(from: Self.squarePNG(.systemBlue, side: 2_100)) != nil {
            fail("settings", "website icons", "a 2,100 px picture was decoded")
        }
        let pdf = NSMutableData()
        if let consumer = CGDataConsumer(data: pdf as CFMutableData), let context = CGContext(consumer: consumer, mediaBox: nil, nil) {
            context.beginPDFPage(nil); context.endPDFPage(); context.closePDF()
        }
        if WebsiteIconLoader.png(from: pdf as Data) != nil { fail("settings", "website icons", "a PDF was taken for an icon") }
        // A name that leads into the local network is never asked (AC5): `localhost` resolves without the network.
        if WebsiteIconLoader.resolvesPublic("localhost") { fail("settings", "website icons", "localhost counts as on the internet") }
        // The real loader's session: no cookies sent or kept, no cache, no stored passwords (AC6).
        let configuration = WebsiteIconLoader.configuration
        if configuration.httpShouldSetCookies || configuration.httpCookieAcceptPolicy != .never
            || configuration.httpCookieStorage != nil || configuration.urlCache != nil || configuration.urlCredentialStorage != nil {
            fail("settings", "website icons", "the session may send or keep cookies, a cache or passwords")
        }
    }

    /// A round mark of one color on clear room, as PNG data.
    static func markPNG(_ color: NSColor) -> Data {
        let image = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 16, dy: 16)).fill()
            return true
        }
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { return Data() }
        return png
    }

    /// A square of one color as PNG data.
    static func squarePNG(_ color: NSColor, side: Int) -> Data {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            color.setFill()
            rect.fill()
            return true
        }
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { return Data() }
        return png
    }
}
#endif
