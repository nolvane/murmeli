import Foundation

/// A note's Markdown as blocks to show formatted (#147, D-79), parsed by Foundation, so no outside library: headings,
/// paragraphs, list items with their marker, quotes and code, each made of styled runs. A single line break is kept as
/// one, so a plain voice note shows as it was written.
public enum NoteMarkdown {
    public enum Kind: Equatable, Sendable {
        case heading(Int)
        case paragraph
        case listItem(marker: String, depth: Int)
        case quote
        case code
    }

    public struct Run: Equatable, Sendable {
        public var text: String
        public var bold = false
        public var italic = false
        public var code = false
        public var strikethrough = false
        public var link: URL?
    }

    public struct Block: Equatable, Sendable {
        public var kind: Kind
        public var runs: [Run]
    }

    public static func blocks(_ source: String) -> [Block] {
        guard let parsed = try? AttributedString(
            markdown: source, options: .init(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible))
        else {
            return source.isEmpty ? [] : [Block(kind: .paragraph, runs: [Run(text: source)])]
        }
        var blocks: [Block] = []
        var currentIdentity: Int?
        // A list item's second paragraph continues it without a second marker.
        var lastListItem: Int?
        for run in parsed.runs {
            var text = String(parsed[run.range].characters)
            let inline = run.inlinePresentationIntent ?? []
            if inline.contains(.softBreak) || inline.contains(.lineBreak) { text = "\n" }
            let components = run.presentationIntent?.components ?? []
            let identity = components.first?.identity ?? -1
            var piece = Run(text: text)
            piece.bold = inline.contains(.stronglyEmphasized)
            piece.italic = inline.contains(.emphasized)
            piece.code = inline.contains(.code)
            piece.strikethrough = inline.contains(.strikethrough)
            piece.link = run.link
            if identity == currentIdentity, !blocks.isEmpty {
                blocks[blocks.count - 1].runs.append(piece)
            } else {
                currentIdentity = identity
                var kind = kind(of: components)
                let listItem = components.first { if case .listItem = $0.kind { true } else { false } }?.identity
                if case let .listItem(_, depth) = kind, let listItem, listItem == lastListItem {
                    kind = .listItem(marker: "", depth: depth)
                }
                lastListItem = listItem
                blocks.append(Block(kind: kind, runs: [piece]))
            }
        }
        // A code block ends with its own line break; the view adds the space between blocks.
        for index in blocks.indices where blocks[index].kind == .code {
            if var last = blocks[index].runs.popLast() {
                while last.text.hasSuffix("\n") { last.text.removeLast() }
                if !last.text.isEmpty { blocks[index].runs.append(last) }
            }
        }
        return blocks.filter { !$0.runs.isEmpty }
    }

    private static func kind(of components: [PresentationIntent.IntentType]) -> Kind {
        var lists = 0
        var marker: String?
        for (index, component) in components.enumerated() {
            switch component.kind {
            case .header(let level):
                return .heading(level)
            case .codeBlock:
                return .code
            case .listItem(let ordinal):
                if marker == nil {
                    let ordered = components.dropFirst(index + 1).first.map { if case .orderedList = $0.kind { true } else { false } } ?? false
                    marker = ordered ? "\(ordinal)." : "•"
                }
            case .orderedList, .unorderedList:
                lists += 1
            default:
                break
            }
        }
        if let marker { return .listItem(marker: marker, depth: max(0, lists - 1)) }
        if components.contains(where: { if case .blockQuote = $0.kind { true } else { false } }) { return .quote }
        return .paragraph
    }
}

extension NoteMarkdown {
    /// The note's text without Markdown signs, one block per line: what the model titles (#147).
    public static func plainText(_ source: String) -> String {
        blocks(source).map { $0.runs.map(\.text).joined() }.joined(separator: "\n")
    }
}

extension VoiceNote {
    /// A note written in the main window (#147) is named after its first line, without Markdown's heading, list and
    /// emphasis signs, cut like a voice note's first words.
    public static func titleForNewNote(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
        var plain = line.replacingOccurrences(of: #"^(#{1,6}\s+|[-*+]\s+|\d+[.)]\s+|>\s*)+"#, with: "",
                                              options: .regularExpression)
        plain = plain.replacingOccurrences(of: #"[*_`~]+"#, with: "", options: .regularExpression)
        plain = plain.replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        let title = fallbackTitle(from: plain)
        return title.isEmpty ? defaultTitle : title
    }
}
