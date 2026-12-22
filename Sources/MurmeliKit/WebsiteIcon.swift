import Foundation

/// Which website icons Murmeli loads, and from where (#237, D-123): a website rule's row shows its site's icon, loaded once
/// from that website itself. Only the rule's own site is asked, over https, never an IP address or a local name.
public enum WebsiteIcon {
    /// What happens to a body longer than its limit.
    public enum Overflow: Sendable {
        /// The start is kept: a page's head is at its start.
        case cut
        /// Nothing is kept: an icon that large is none.
        case refuse
    }

    /// The most read of a page, whose head is at its start.
    public static let pageLimit = 256 * 1024
    /// The largest icon file read.
    public static let iconLimit = 1024 * 1024

    /// Names that stay inside a home or office network. Loading one could make macOS ask for the Local Network
    /// permission, a prompt nobody asked for.
    private static let localSuffixes = [".local", ".localhost", ".home.arpa", ".internal", ".lan"]

    /// Whether a host's icon may be loaded at all: a public name with a dot, in the form a rule stores it. Never an IP
    /// address, `localhost` or a local name.
    public static func fetchable(host: String) -> Bool {
        guard !host.isEmpty, host.contains("."),
              host.allSatisfy({ ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "." || $0 == "-" })
        else { return false }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.allSatisfy({ !$0.isEmpty }) else { return false }
        // An IPv4 address, also in a short or hexadecimal form (`10.1`, `0x7f.1`), ends in a number; IPv6 has colons, which
        // the characters above already refuse.
        if let last = labels.last, last.allSatisfy(\.isNumber) || last.hasPrefix("0x") { return false }
        if localSuffixes.contains(where: { host.hasSuffix($0) }) { return false }
        return true
    }

    /// Whether an address may be asked for a rule's icon: https, a fetchable host, and the rule's own site, which is its
    /// host or a subdomain of it (`www.`). Not the domain it belongs to: `user.github.io` is not `github.io`'s. Applied to the
    /// page, every redirect and the icon, so no other service learns which websites have rules.
    public static func allows(_ url: URL, for ruleHost: String) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              let host = url.host(percentEncoded: false)?.lowercased(), fetchable(host: host)
        else { return false }
        let rule = ruleHost.lowercased()
        return host == rule || host.hasSuffix("." + rule)
    }

    /// The icon addresses to try, best first: from the page's head the tab icons (`rel` icon) by size (the smallest of at
    /// least 48 px, then larger ones, then those without a size, then smaller ones), then the home screen icons
    /// (apple-touch-icon), then `/favicon.ico` of the page's host. SVG is left out (no image reader here takes it), and so
    /// are addresses `allows` refuses.
    public static func candidates(html: String, page: URL, ruleHost: String) -> [URL] {
        let head = html.range(of: "</head", options: .caseInsensitive).map { String(html[..<$0.lowerBound]) } ?? html
        var found: [(url: URL, rank: Int, order: Int)] = []
        for (order, tag) in tags(named: "link", in: head).enumerated() {
            let rel = (tag["rel"] ?? "").lowercased().split(whereSeparator: \.isWhitespace)
            let tab = rel.contains("icon"), touch = rel.contains("apple-touch-icon") || rel.contains("apple-touch-icon-precomposed")
            guard tab || touch, let href = tag["href"].map(decodeEntities), !href.isEmpty,
                  let url = URL(string: href, relativeTo: page)?.absoluteURL, allows(url, for: ruleHost),
                  !(tag["type"] ?? "").lowercased().contains("svg"), !url.path.lowercased().hasSuffix(".svg")
            else { continue }
            found.append((url, rank(sizes: tag["sizes"]) + (tab ? 0 : 10_000_000), order))
        }
        var urls = found.sorted { ($0.rank, $0.order) < ($1.rank, $1.order) }.map(\.url)
        if let host = page.host(percentEncoded: false),
           let favicon = URL(string: "https://\(host)/favicon.ico"), allows(favicon, for: ruleHost) {
            urls.removeAll { $0 == favicon }
            urls.append(favicon)
        }
        var seen = Set<URL>()
        return urls.filter { seen.insert($0).inserted }
    }

    /// Whether a resolved address is on the internet: not loopback, private, shared (100.64/10), link-local, unique local,
    /// multicast or reserved. A name that resolves to one is not asked, so no request reaches the local network and macOS
    /// never asks for the Local Network permission.
    public static func isPublic(address: String) -> Bool {
        var v4 = in_addr(), v6 = in6_addr()
        if inet_pton(AF_INET, address, &v4) == 1 {
            let bytes = withUnsafeBytes(of: v4.s_addr) { Array($0) }
            return isPublic(v4: bytes)
        }
        guard inet_pton(AF_INET6, address.split(separator: "%").first.map(String.init) ?? address, &v6) == 1 else { return false }
        let b = withUnsafeBytes(of: v6) { Array($0) }
        // An IPv4 address inside IPv6 (::ffff:a.b.c.d, and the NAT64 prefix 64:ff9b::/96) counts as that address.
        if b[0..<10].allSatisfy({ $0 == 0 }) && b[10] == 0xff && b[11] == 0xff { return isPublic(v4: Array(b[12..<16])) }
        if Array(b[0..<12]) == [0x00, 0x64, 0xff, 0x9b, 0, 0, 0, 0, 0, 0, 0, 0] { return isPublic(v4: Array(b[12..<16])) }
        if b[0..<15].allSatisfy({ $0 == 0 }) { return false } // :: and ::1
        if b[0] == 0xfe && b[1] & 0xc0 == 0x80 { return false } // fe80::/10 link-local
        if b[0] & 0xfe == 0xfc { return false } // fc00::/7 unique local
        if b[0] == 0xff { return false } // multicast
        if b[0] == 0x20 && b[1] == 0x01 && b[2] == 0x0d && b[3] == 0xb8 { return false } // 2001:db8::/32 documentation
        return true
    }

    private static func isPublic(v4 b: [UInt8]) -> Bool {
        switch (b[0], b[1]) {
        case (0, _), (10, _), (127, _): return false
        case (100, 64...127): return false
        case (169, 254), (192, 168): return false
        case (172, 16...31): return false
        case (198, 18...19): return false
        case (192, 0) where b[2] == 0 || b[2] == 2: return false
        case (198, 51) where b[2] == 100, (203, 0) where b[2] == 113: return false
        case (224...255, _): return false
        default: return true
        }
    }

    /// How an icon reads on a ground, from its pixels (RGBA, 8 bits each, premultiplied by alpha): one with much clear room and a dark or a light
    /// mark would vanish on a ground of its own tone, so the row puts it on a plate (#237, AC12).
    public enum Tone: Equatable, Sendable { case filled, dark, light, mixed }

    public static func tone(rgba: [UInt8]) -> Tone {
        let pixels = rgba.count / 4
        guard pixels > 0 else { return .mixed }
        var clear = 0, weight = 0.0, light = 0.0
        for index in 0..<pixels {
            let alpha = Double(rgba[index * 4 + 3]) / 255
            if alpha < 0.1 { clear += 1; continue }
            let r = Double(rgba[index * 4]), g = Double(rgba[index * 4 + 1]), b = Double(rgba[index * 4 + 2])
            // The mark's own color: premultiplied, so divided by its alpha.
            let luminance = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255 / max(alpha, 0.1)
            weight += alpha
            light += min(luminance, 1) * alpha
        }
        guard Double(clear) / Double(pixels) >= 0.3, weight > 0 else { return .filled }
        let average = light / weight
        return average < 0.25 ? .dark : average > 0.8 ? .light : .mixed
    }

    /// Reads a body up to a limit.
    public static func collect<S: AsyncSequence>(_ bytes: S, limit: Int, overflow: Overflow) async throws -> Data?
    where S.Element == UInt8 {
        var data = Data()
        data.reserveCapacity(min(limit, 64 * 1024))
        for try await byte in bytes {
            if data.count == limit { return overflow == .cut ? data : nil }
            data.append(byte)
        }
        return data
    }

    /// Lower is better: 48 px and up from the smallest, then no size, then below 48 px from the largest.
    private static func rank(sizes: String?) -> Int {
        let sides = (sizes ?? "").lowercased().split(whereSeparator: \.isWhitespace).compactMap { size -> Int? in
            let parts = size.split(separator: "x")
            // The page writes these: anything but an icon's size counts as none.
            guard parts.count == 2, let width = Int(parts[0]), let height = Int(parts[1]),
                  (1...10_000).contains(width), (1...10_000).contains(height) else { return nil }
            return min(width, height)
        }
        guard let side = sides.filter({ $0 >= 48 }).min() ?? sides.max() else { return 2_000_000 }
        return side >= 48 ? side : 3_000_000 - side
    }

    /// The attributes of every tag of a name, lowercased names.
    private static func tags(named name: String, in html: String) -> [[String: String]] {
        // Bounded, so a page of unclosed tags can't make the search take long.
        guard let tag = try? NSRegularExpression(pattern: "<\(name)\\b([^<>]{0,2000})>", options: .caseInsensitive),
              let attribute = try? NSRegularExpression(
                pattern: #"([a-zA-Z_:][-a-zA-Z0-9_:.]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))"#)
        else { return [] }
        let text = html as NSString
        return tag.matches(in: html, range: NSRange(location: 0, length: text.length)).map { match in
            let inside = text.substring(with: match.range(at: 1))
            let insideText = inside as NSString
            var values: [String: String] = [:]
            for found in attribute.matches(in: inside, range: NSRange(location: 0, length: insideText.length)) {
                let key = insideText.substring(with: found.range(at: 1)).lowercased()
                let value = (2...4).lazy.map { found.range(at: $0) }.first { $0.location != NSNotFound }
                    .map { insideText.substring(with: $0) } ?? ""
                if values[key] == nil { values[key] = value }
            }
            return values
        }
    }

    /// The entities an address in HTML may hold.
    private static func decodeEntities(_ text: String) -> String {
        text.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&#38;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
