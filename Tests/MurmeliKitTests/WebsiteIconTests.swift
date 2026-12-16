import Foundation
import MurmeliKit
import Testing

@Suite("Website icons (#237, D-123)")
struct WebsiteIconTests {
    @Test("Only a public name is loaded: never an IP address, localhost or a local name, which could make macOS ask for the Local Network permission")
    func fetchable() {
        for host in ["example.com", "mail.example.com", "web.example.org", "xn--zrichsee-o2a.ch", "a-b.example.org"] {
            #expect(WebsiteIcon.fetchable(host: host), "\(host)")
        }
        for host in ["localhost", "example", "printer.local", "nas.home.arpa", "box.lan", "db.internal", "app.localhost",
                     "10.0.0.1", "192.168.1.20", "127.0.0.1", "::1", "[::1]", "fe80::1", "2001:db8::1", "1.2.3.4",
                     "10.1", "0x7f.1", "192.168.0x1.1", "a.0x7f",
                     "example.com/x", "exa mple.com", "Example.com", "", ".com", "example..com", "user@example.com"] {
            #expect(!WebsiteIcon.fetchable(host: host), "\(host)")
        }
    }

    @Test("Only the rule's own site is asked, over https: the host or a subdomain of it, never the domain it belongs to")
    func allows() {
        func url(_ string: String) -> URL { URL(string: string)! }
        #expect(WebsiteIcon.allows(url("https://example.com/"), for: "example.com"))
        #expect(WebsiteIcon.allows(url("https://www.example.com/favicon.ico"), for: "example.com"))
        #expect(!WebsiteIcon.allows(url("https://example.com/favicon.ico"), for: "mail.example.com"))
        #expect(!WebsiteIcon.allows(url("https://github.io/"), for: "user.github.io"))
        #expect(WebsiteIcon.allows(url("https://EXAMPLE.com/a.png"), for: "example.com"))
        #expect(!WebsiteIcon.allows(url("http://example.com/"), for: "example.com"))
        #expect(!WebsiteIcon.allows(url("https://cdn.other.net/icon.png"), for: "example.com"))
        #expect(!WebsiteIcon.allows(url("https://accounts.example.com/"), for: "mail.example.com"))
        #expect(!WebsiteIcon.allows(url("https://notexample.com/"), for: "example.com"))
        #expect(!WebsiteIcon.allows(url("https://com/"), for: "example.com"))
        #expect(!WebsiteIcon.allows(url("https://10.0.0.1/"), for: "example.com"))
        #expect(!WebsiteIcon.allows(url("https://printer.local/"), for: "printer.local"))
        #expect(!WebsiteIcon.allows(url("ftp://example.com/icon.png"), for: "example.com"))
        #expect(!WebsiteIcon.allows(url("https://user:pw@example.com/"), for: "example.com"))
    }

    @Test("Tab icons first, the smallest of at least 48 px, then larger, unsized and smaller ones, then home screen icons; no SVG; favicon.ico last")
    func candidates() {
        let page = URL(string: "https://www.example.com/start/")!
        let html = """
            <!doctype html><html><HEAD>
            <link rel="icon" href="/small.png" sizes="16x16">
            <link rel='shortcut icon' href='favicon-any.png'>
            <link rel="apple-touch-icon" href="//www.example.com/touch.png" sizes="180x180">
            <link href="/i/64.png?v=1&amp;x=2" rel="icon" sizes="64x64" type="image/png">
            <link rel="icon" href="/mask.svg" type="image/svg+xml">
            <link rel="icon" href="https://cdn.other.net/x.png" sizes="96x96">
            <link rel="icon" href="http://www.example.com/insecure.png" sizes="48x48">
            <link rel="stylesheet" href="/style.css">
            <link rel="mask-icon" href="/pinned.svg">
            </head><body><link rel="icon" href="/body.png" sizes="48x48"></body></html>
            """
        let found = WebsiteIcon.candidates(html: html, page: page, ruleHost: "example.com").map(\.absoluteString)
        #expect(found == [
            "https://www.example.com/i/64.png?v=1&x=2",
            "https://www.example.com/start/favicon-any.png",
            "https://www.example.com/small.png",
            "https://www.example.com/touch.png",
            "https://www.example.com/favicon.ico",
        ])
    }

    @Test("A page without icons, or no page at all, still tries favicon.ico; it is not listed twice")
    func faviconOnly() {
        let page = URL(string: "https://example.com/")!
        #expect(WebsiteIcon.candidates(html: "<html><head><title>x</title></head></html>", page: page, ruleHost: "example.com")
            .map(\.absoluteString) == ["https://example.com/favicon.ico"])
        #expect(WebsiteIcon.candidates(html: "", page: page, ruleHost: "example.com").map(\.absoluteString)
            == ["https://example.com/favicon.ico"])
        #expect(WebsiteIcon.candidates(html: #"<link rel="icon" href="/favicon.ico">"#, page: page, ruleHost: "example.com")
            .map(\.absoluteString) == ["https://example.com/favicon.ico"])
    }

    @Test("Only an address on the internet is asked: never loopback, private, shared, link-local, unique local or multicast")
    func publicAddresses() {
        for address in ["17.253.144.10", "140.82.121.4", "2a00:1450:4001:80b::2005", "2606:4700::6810:84e5", "::ffff:8.8.8.8"] {
            #expect(WebsiteIcon.isPublic(address: address), "\(address)")
        }
        for address in ["127.0.0.1", "10.2.3.4", "172.16.0.1", "172.31.255.255", "192.168.1.1", "100.64.0.1", "169.254.1.1",
                        "0.0.0.0", "224.0.0.251", "255.255.255.255", "198.18.0.1", "::1", "::", "fe80::1%en0", "fd12:3456::1",
                        "ff02::fb", "::ffff:192.168.1.1", "64:ff9b::a00:1", "2001:db8::1", "not an address", ""] {
            #expect(!WebsiteIcon.isPublic(address: address), "\(address)")
        }
    }

    @Test("A dark or light mark on a clear ground is told apart from a filled icon, so it can get a plate")
    func tone() {
        func icon(clear: Int, mark: (UInt8, UInt8, UInt8)) -> [UInt8] {
            var pixels: [UInt8] = []
            for index in 0..<100 { pixels += index < clear ? [0, 0, 0, 0] : [mark.0, mark.1, mark.2, 255] }
            return pixels
        }
        #expect(WebsiteIcon.tone(rgba: icon(clear: 60, mark: (0, 0, 0))) == .dark)
        #expect(WebsiteIcon.tone(rgba: icon(clear: 60, mark: (250, 250, 250))) == .light)
        #expect(WebsiteIcon.tone(rgba: icon(clear: 60, mark: (30, 120, 220))) == .mixed)
        #expect(WebsiteIcon.tone(rgba: icon(clear: 10, mark: (0, 0, 0))) == .filled)
        // Half-clear edges, premultiplied, keep the mark's own tone.
        #expect(WebsiteIcon.tone(rgba: Array(repeating: [0, 0, 0, 0], count: 50).flatMap { $0 }
            + Array(repeating: [120, 120, 120, 128], count: 50).flatMap { $0 }) == .light)
        #expect(WebsiteIcon.tone(rgba: []) == .mixed)
    }

    @Test("A page of unclosed tags is searched quickly")
    func unclosedTags() {
        let html = String(repeating: "<link rel=\"icon\" href=\"/a.png\" ", count: 8_000)
        let start = Date()
        _ = WebsiteIcon.candidates(html: html, page: URL(string: "https://example.com/")!, ruleHost: "example.com")
        #expect(Date().timeIntervalSince(start) < 1)
    }

    @Test("A body is read up to its limit: a page is cut there, an icon over it counts as none")
    func collect() async throws {
        let bytes = Array(repeating: UInt8(7), count: 1_000)
        let all = try await WebsiteIcon.collect(Bytes(bytes), limit: 1_000, overflow: .refuse)
        #expect(all?.count == 1_000)
        let cut = try await WebsiteIcon.collect(Bytes(bytes), limit: 300, overflow: .cut)
        #expect(cut?.count == 300)
        let refused = try await WebsiteIcon.collect(Bytes(bytes), limit: 999, overflow: .refuse)
        #expect(refused == nil)
    }
}

/// A byte sequence like a response's.
private struct Bytes: AsyncSequence {
    typealias Element = UInt8
    let bytes: [UInt8]
    init(_ bytes: [UInt8]) { self.bytes = bytes }
    struct AsyncIterator: AsyncIteratorProtocol {
        var rest: ArraySlice<UInt8>
        mutating func next() async throws -> UInt8? { rest.popFirst() }
    }
    func makeAsyncIterator() -> AsyncIterator { AsyncIterator(rest: bytes[...]) }
}
