import AppKit
import ImageIO
import MurmeliKit
import UniformTypeIdentifiers

/// The icons of the website rules' sites, for Settings → Rewriting (#237, D-123), kept like apps' icons (D-85): each site
/// is looked up once, and a row without one shows the globe. An icon is loaded once from the website itself and kept as a
/// small PNG in Murmeli's caches folder on this Mac, never in the synced Murmeli folder; removing the rule deletes it.
@MainActor
final class WebsiteIcons: ObservableObject {
    static let shared = WebsiteIcons(folder: nil)

    /// `~/Library/Caches/<bundle ID>/Website icons`.
    nonisolated static var defaultFolder: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent(Bundle.main.bundleIdentifier ?? AppInfo.name, isDirectory: true)
            .appendingPathComponent("Website icons", isDirectory: true)
    }

    /// An icon and how its mark reads on a ground.
    struct Icon {
        let image: NSImage
        let tone: WebsiteIcon.Tone
    }

    /// The icons found, by host.
    @Published private(set) var icons: [String: Icon] = [:]
    /// Where the icons are kept. Nil until the app's normal start sets it (or `demo check` a throwaway folder): the previews
    /// never read a kept icon, so a real site's logo can't reach a picture in the repository.
    var folder: URL? {
        didSet { icons = [:]; tried = []; read = []; pending = []; plated = [:]; wanted = [] }
    }
    /// Loads a host's icon from the website, as a PNG. Nil, so nothing goes online, until the app's normal start sets it:
    /// `demo check`, `render-previews` and the test build never load one.
    var loader: (@MainActor (String) async -> Data?)?
    /// Hosts asked from the website in this run, found or not, so a site without an icon is asked once per run.
    private var tried: Set<String> = []
    /// Hosts looked for in the folder.
    private var read: Set<String> = []
    /// Hosts that have a rule: a load that finishes after its rule went is dropped.
    private var wanted: Set<String> = []
    private var pending: [String] = []
    private var running = false
    /// Icons drawn on a plate, by host and ground.
    private var plated: [String: NSImage] = [:]

    init(folder: URL?) {
        self.folder = folder
    }

    /// The site's icon for a ground, nil while there is none (the row shows the globe). A dark mark on clear room gets a
    /// light plate on a dark ground, a light mark a dark plate on a light one, so it never vanishes (AC12).
    func image(for host: String, dark: Bool) -> NSImage? {
        guard let icon = icons[host] else { return nil }
        guard (icon.tone == .dark && dark) || (icon.tone == .light && !dark) else { return icon.image }
        let key = host + (dark ? "/dark" : "/light")
        if let image = plated[key] { return image }
        let image = Self.plate(icon.image, color: dark ? NSColor(white: 0.94, alpha: 1) : NSColor(white: 0.22, alpha: 1))
        plated[key] = image
        return image
    }

    /// Shows an icon without loading or keeping it: `render-previews`' stand-ins.
    func preset(_ image: NSImage, for host: String) {
        icons[host] = Icon(image: image, tone: Self.tone(of: image))
    }

    /// Shows the kept icons of these hosts and, when `mayLoad`, loads the missing ones one at a time, off the main thread.
    /// The loads run in a task of their own, so leaving the page or adding a rule meanwhile doesn't cut one off.
    func show(_ hosts: [String], mayLoad: Bool) async {
        guard let folder else { return }
        wanted.formUnion(hosts)
        let hosts = hosts.filter { WebsiteIcon.fetchable(host: $0) && icons[$0] == nil }
        for host in hosts where !read.contains(host) {
            read.insert(host)
            let file = Self.file(for: host, in: folder)
            let found = await Task.detached { () -> Icon? in
                guard let data = try? Data(contentsOf: file), let image = NSImage(data: data) else { return nil }
                return Icon(image: image, tone: Self.tone(of: image))
            }.value
            if let found, folder == self.folder, wanted.contains(host) { icons[host] = found }
        }
        guard mayLoad, loader != nil else {
            // Rewriting turned off: nothing more is asked.
            pending.removeAll()
            return
        }
        pending += hosts.filter { icons[$0] == nil && !tried.contains($0) && !pending.contains($0) }
        guard !running, !pending.isEmpty else { return }
        running = true
        Task { await drain(folder) }
    }

    /// Loads the waiting sites one after another.
    private func drain(_ folder: URL) async {
        defer { running = false }
        while !pending.isEmpty, folder == self.folder {
            let host = pending.removeFirst()
            guard icons[host] == nil, !tried.contains(host), wanted.contains(host), let loader else { continue }
            tried.insert(host)
            guard let png = await loader(host), let image = NSImage(data: png),
                  folder == self.folder, wanted.contains(host) else { continue }
            let file = Self.file(for: host, in: folder)
            let written = await Task.detached {
                do {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try png.write(to: file, options: .atomic)
                    return true
                } catch {
                    return false
                }
            }.value
            if !written { Log.app.error("Website icon not kept") }
            // The rule may have gone while the file was written.
            guard wanted.contains(host), folder == self.folder else {
                try? FileManager.default.removeItem(at: file)
                continue
            }
            icons[host] = Icon(image: image, tone: Self.tone(of: image))
        }
    }

    /// Deletes the icons of sites that no longer have a rule; an Undo loads one again.
    func prune(keeping hosts: [String]) {
        guard let folder else { return }
        let kept = Set(hosts)
        wanted = kept
        for host in icons.keys where !kept.contains(host) { icons[host] = nil }
        plated = plated.filter { kept.contains(String($0.key.split(separator: "/")[0])) }
        read.formIntersection(kept)
        tried.formIntersection(kept)
        pending.removeAll { !kept.contains($0) }
        Task.detached {
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for file in files where file.pathExtension == "png" && !kept.contains(file.deletingPathExtension().lastPathComponent) {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    /// A host is a file name as it is: `WebsiteIcon.fetchable` lets only letters, digits, dots and hyphens through.
    nonisolated static func file(for host: String, in folder: URL) -> URL {
        folder.appendingPathComponent(host + ".png", isDirectory: false)
    }

    /// How the icon's mark reads, from its pixels at 32 px.
    nonisolated static func tone(of image: NSImage) -> WebsiteIcon.Tone {
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return .mixed }
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn ? WebsiteIcon.tone(rgba: pixels) : .mixed
    }

    /// The icon on a rounded plate of a color, the mark a little smaller.
    private static func plate(_ image: NSImage, color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            color.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 14, yRadius: 14).fill()
            image.draw(in: rect.insetBy(dx: 9, dy: 9), from: .zero, operation: .sourceOver, fraction: 1)
            return true
        }
    }
}

/// Loads a website's icon from the website itself (#237, D-123): its page's head names the icon, else `/favicon.ico`. No
/// cookies, no cache, no stored passwords or certificates, "Murmeli" as the only description of the client, https only, only
/// the rule's own site, also after a redirect, and no name that resolves to a local network address (checked before each
/// request; the system looks the name up again to connect). The log says how it went, never which site.
enum WebsiteIconLoader {
    /// The side of the PNG kept: a row shows 24 pt, so 48 px on a Retina display, with room to spare.
    static let side = 64
    /// The longest a site may take, all requests together.
    static let timeLimit: Double = 20
    /// The image formats read; anything else (PDF, SVG, TIFF…) is no icon.
    static let formats: Set<String> = Set([UTType.png, .ico, .jpeg, .gif, .bmp, .webP].map(\.identifier))
    /// The largest side an icon file may claim, so a small file can't make Murmeli decode a huge picture.
    static let largestSide = 2_048

    static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = timeLimit
        configuration.waitsForConnectivity = false
        // Fixed, so the request tells nothing of this Mac's languages or system.
        configuration.httpAdditionalHeaders = ["User-Agent": AppInfo.name, "Accept-Language": "en"]
        return configuration
    }

    /// The icon as a PNG, or nil when the site has none Murmeli can show, can't be reached, isn't allowed or takes longer
    /// than `timeLimit`. The answer comes at the limit at the latest, even while a name is still being looked up: the queue
    /// waits for no site longer.
    static func load(host: String) async -> Data? {
        guard WebsiteIcon.fetchable(host: host) else { return nil }
        let work = Task.detached { await attempt(host: host) }
        let first = FirstAnswer()
        let png: Data? = await withCheckedContinuation { continuation in
            first.set(continuation)
            let timer = Task.detached {
                try? await Task.sleep(nanoseconds: UInt64(timeLimit * 1_000_000_000))
                work.cancel()
                first.answer(nil)
            }
            Task.detached {
                first.answer(await work.value)
                timer.cancel()
            }
        }
        Log.app.info("Website icon: \(png == nil ? "none" : "loaded", privacy: .public)")
        return png
    }

    private static func attempt(host: String) async -> Data? {
        let session = URLSession(configuration: configuration, delegate: SessionGuard(ruleHost: host), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        // The rule keeps the name without `www.`: a site that answers only under `www.` is asked there too.
        let pages = [host, "www." + host].compactMap { URL(string: "https://\($0)/") }
        var candidates = pages.flatMap { WebsiteIcon.candidates(html: "", page: $0, ruleHost: host) }
        for page in pages where !Task.isCancelled {
            if let (data, final) = await fetch(page, accept: "text/html", limit: WebsiteIcon.pageLimit, overflow: .cut,
                                               in: session, ruleHost: host) {
                candidates = WebsiteIcon.candidates(html: String(decoding: data, as: UTF8.self), page: final, ruleHost: host)
                break
            }
        }
        for url in candidates.prefix(3) where !Task.isCancelled {
            if let (data, _) = await fetch(url, accept: "image/*", limit: WebsiteIcon.iconLimit, overflow: .refuse,
                                           in: session, ruleHost: host),
               let png = png(from: data) {
                return png
            }
        }
        return nil
    }

    /// A body and the address it came from, nil on an error, a status other than 2xx, or an address not allowed.
    private static func fetch(_ url: URL, accept: String, limit: Int, overflow: WebsiteIcon.Overflow,
                              in session: URLSession, ruleHost: String) async -> (Data, URL)? {
        guard WebsiteIcon.allows(url, for: ruleHost), let host = url.host(percentEncoded: false),
              await Task.detached(operation: { resolvesPublic(host) }).value
        else { return nil }
        var request = URLRequest(url: url)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let final = http.url, WebsiteIcon.allows(final, for: ruleHost),
                  let data = try await WebsiteIcon.collect(bytes, limit: limit, overflow: overflow), !data.isEmpty
            else { bytes.task.cancel(); return nil }
            return (data, final)
        } catch {
            return nil
        }
    }

    /// Whether the name resolves, and only to addresses on the internet: a name that leads into the local network (a
    /// router's name, an office name, a subdomain pointing at 192.168…) is not asked, so macOS never asks for the Local
    /// Network permission (AC5).
    nonisolated static func resolvesPublic(_ host: String) -> Bool {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        hints.ai_flags = AI_ADDRCONFIG
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, "443", &hints, &list) == 0, let first = list else { return false }
        defer { freeaddrinfo(list) }
        var entry: UnsafeMutablePointer<addrinfo>? = first
        while let current = entry {
            var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(current.pointee.ai_addr, current.pointee.ai_addrlen, &name, socklen_t(name.count), nil, 0,
                              NI_NUMERICHOST) == 0,
                  WebsiteIcon.isPublic(address: String(cString: name)) else { return false }
            entry = current.pointee.ai_next
        }
        return true
    }

    /// The image in one of `formats`, no larger than `largestSide`, drawn into a square PNG of `side` pixels, aspect-fit;
    /// nil for anything else. The decoder makes a small copy and never holds the whole picture.
    nonisolated static func png(from data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source) as String?, formats.contains(type)
        else { return nil }
        // An .ico holds several sizes: the largest allowed one.
        var best: (index: Int, side: Int)?
        for index in 0..<CGImageSourceGetCount(source) {
            guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int,
                  width > 0, height > 0, max(width, height) <= largestSide else { continue }
            if max(width, height) > best?.side ?? 0 { best = (index, max(width, height)) }
        }
        guard let best, let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, best.index, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: false,
        ] as CFDictionary),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let scale = CGFloat(side) / CGFloat(max(thumbnail.width, thumbnail.height))
        let width = CGFloat(thumbnail.width) * scale, height = CGFloat(thumbnail.height) * scale
        context.interpolationQuality = .high
        context.draw(thumbnail, in: CGRect(x: (CGFloat(side) - width) / 2, y: (CGFloat(side) - height) / 2,
                                           width: width, height: height))
        guard let image = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
}

/// The first of two answers, once: the load's or the time limit's.
private final class FirstAnswer: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Data?, Never>?
    private var early: Data??

    func set(_ continuation: CheckedContinuation<Data?, Never>) {
        lock.lock()
        defer { lock.unlock() }
        if let early { continuation.resume(returning: early) } else { self.continuation = continuation }
    }

    func answer(_ value: Data?) {
        lock.lock()
        defer { lock.unlock() }
        if let continuation {
            continuation.resume(returning: value)
            self.continuation = nil
            early = .some(nil) // answered: later answers are dropped
        } else if early == nil {
            early = .some(value)
        }
    }
}

/// Follows a redirect only to an address the rule's icon may come from, and answers no sign-in or certificate request.
private final class SessionGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let ruleHost: String
    init(ruleHost: String) { self.ruleHost = ruleHost }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, WebsiteIcon.allows(url, for: ruleHost),
              let host = url.host(percentEncoded: false), WebsiteIconLoader.resolvesPublic(host)
        else { return completionHandler(nil) }
        completionHandler(request)
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        answer(challenge, completionHandler)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        answer(challenge, completionHandler)
    }

    /// The server's certificate is checked as usual; every other challenge (a password, a client certificate) is refused.
    private func answer(_ challenge: URLAuthenticationChallenge,
                        _ completionHandler: (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {
            completionHandler(.performDefaultHandling, nil)
        } else {
            completionHandler(.cancelAuthenticationChallenge, nil)
        }
    }
}
