/// The text as VoiceOver reads it: without the marks, and with what a block is said before it, such as "Checkbox,
/// done". It knows which place in it is which place in the text.
public struct SpokenText: Hashable, Sendable {
    private struct Part: Hashable, Sendable {
        /// In the text.
        var source: Range<Int>
        /// In `string`, in UTF-16 units; as long as `source`, unless it is said in place of marks.
        var spoken: Range<Int>
        var isSaid: Bool
    }

    public private(set) var string = ""
    private var parts: [Part] = []
    private var length = 0

    public init(_ document: MarkdownDocument) {
        for line in document.lines {
            if let words = Self.words(for: line) { add(words, line.start..<line.contentStart, isSaid: true) }
            for part in document.shown(in: line.start..<line.next) { add(document.string(part), part, isSaid: false) }
        }
    }

    private mutating func add(_ text: String, _ source: Range<Int>, isSaid: Bool) {
        let end = length + text.utf16.count
        string += text
        parts.append(Part(source: source, spoken: length..<end, isSaid: isSaid))
        length = end
    }

    /// What a block is; nil for text, and for the lines of code after the first one.
    static func words(for line: MarkdownLine) -> String? {
        let kind: String? = switch line.kind {
        case .title, .text, .code, .fence(opens: false): nil
        case .heading(level: 1): "Heading, "
        case .heading: "Subheading, "
        case .bullet: "Bullet, "
        case .numbered(let number, let delimiter): "\(number)\(delimiter) "
        case .checkbox(let isDone): isDone ? "Checkbox, done, " : "Checkbox, not done, "
        case .rule: "Separator"
        case .fence(opens: true): "Code, "
        }
        return line.quoteDepth > 0 && line.kind != .code ? "Quote, " + (kind ?? "") : kind
    }

    /// The place in `string` for one in the text.
    public func spoken(_ place: Int) -> Int {
        guard let index = parts.lastIndex(where: { $0.source.lowerBound <= place }) else { return 0 }
        let part = parts[index]
        if part.isSaid { return place >= part.source.upperBound ? part.spoken.upperBound : part.spoken.lowerBound }
        return part.spoken.lowerBound + min(place - part.source.lowerBound, part.spoken.count)
    }

    /// The place in the text for one in `string`.
    public func source(_ place: Int) -> Int {
        guard let part = parts.last(where: { $0.spoken.lowerBound <= place }) else { return 0 }
        if part.isSaid { return place >= part.spoken.upperBound ? part.source.upperBound : part.source.lowerBound }
        return part.source.lowerBound + min(place - part.spoken.lowerBound, part.source.count)
    }

    public func spoken(_ range: Range<Int>) -> Range<Int> {
        let start = spoken(range.lowerBound)
        return start..<max(start, spoken(range.upperBound))
    }

    public func source(_ range: Range<Int>) -> Range<Int> {
        let start = source(range.lowerBound)
        return start..<max(start, source(range.upperBound))
    }
}

// MARK: Block by block

extension SpokenText {
    /// A block as VoiceOver reads it where every block is an element of its own, as on the iPhone.
    public struct Block: Hashable, Sendable {
        /// Several for code only.
        public let lines: ClosedRange<Int>
        public let kind: BlockKind
        public let text: String
        public let links: [Link]
    }

    public struct Link: Hashable, Sendable {
        public let name: String
        public let address: String
    }

    /// Everything but the empty lines, which say nothing.
    public static func blocks(of document: MarkdownDocument) -> [Block] {
        var blocks: [Block] = []
        var index = 0
        while index < document.lines.count {
            let line = document.lines[index]
            var last = index
            if let code = document.codeBlock(at: index) { last = code.closing ?? code.content.last ?? index }
            let text = document.shownText(in: line.start..<document.lines[last].end)
            let words = words(for: line) ?? ""
            if !text.isEmpty || !words.isEmpty {
                let links = document.spans(in: index).compactMap { span in
                    if case .link(let address) = span.kind {
                        Link(name: document.shownText(in: span.content), address: address)
                    } else {
                        nil
                    }
                }
                blocks.append(Block(lines: index...last, kind: line.kind, text: words + text, links: links))
            }
            index = last + 1
        }
        return blocks
    }
}
