/// What a line of a text in Markdown is. The editor shows every line as one block.
public enum BlockKind: Hashable, Sendable {
    /// The first line of a Note, which is plain text.
    case title
    /// Text, also every line in Markdown that the editor does not know: it is shown as it is.
    case text
    case heading(level: Int)
    case bullet
    /// An item of a numbered list, with the number that is shown: the items are counted, whatever the text says.
    case numbered(Int, delimiter: Character)
    case checkbox(isDone: Bool)
    case rule
    /// A line of a code block.
    case code
    /// The line of backticks before (`opens`) or after the lines of a code block. It is not shown.
    case fence(opens: Bool)

    public var isListItem: Bool {
        switch self {
        case .bullet, .numbered, .checkbox: true
        default: false
        }
    }

    public var isCheckbox: Bool { if case .checkbox = self { true } else { false } }
}

/// One line of a text in Markdown: what it is, and which of its characters are marks that the editor does not show.
/// All places are in UTF-16 units, as the text views of the system count.
public struct MarkdownLine: Hashable, Sendable {
    /// Where it starts in the whole text.
    public internal(set) var start: Int
    /// Without the line break.
    public let length: Int
    public let breakLength: Int
    public let kind: BlockKind
    public let quoteDepth: Int
    /// How many list items it stands in: 0 for an item of a list that is in no other one.
    public let level: Int
    /// Whether it belongs to a checkbox that is ticked, as the item itself or a further line of its text.
    public let isDone: Bool
    /// The length of the marks at its start, such as `- [ ] `.
    public let prefix: Int
    /// What is formatted in it. The places count from its start.
    public let spans: [InlineSpan]
    /// The marks of `spans` in their order.
    let marks: [InlineMark]
    /// What the next line needs to know.
    let state: ScanState

    public var end: Int { start + length }
    /// Where the next line starts.
    public var next: Int { end + breakLength }
    public var range: Range<Int> { start..<end }
    /// Where its text starts.
    public var contentStart: Int { start + prefix }
    public var content: Range<Int> { contentStart..<end }
}

/// Text that is formatted within a line.
public struct InlineSpan: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case bold, italic, strikethrough, code
        case link(String)
        /// A character that a backslash keeps from being a mark.
        case escape

        /// White space next to the marks of these makes them plain characters again.
        var isEmphasis: Bool { self == .bold || self == .italic || self == .strikethrough }
        var isLink: Bool { if case .link = self { true } else { false } }
    }

    public let kind: Kind
    /// With its marks.
    public let range: Range<Int>
    /// Without them. The same as `range` for an address that is a link by itself.
    public let content: Range<Int>
}

/// The marks on one side of a span, such as `**` or `](https://…)`.
struct InlineMark: Hashable, Sendable {
    let range: Range<Int>
    /// The index of its span in the line.
    let span: Int
    let opens: Bool

    static func all(of spans: [InlineSpan]) -> [InlineMark] {
        spans.enumerated().flatMap { index, span in
            [InlineMark(range: span.range.lowerBound..<span.content.lowerBound, span: index, opens: true),
             InlineMark(range: span.content.upperBound..<span.range.upperBound, span: index, opens: false)]
        }
        .filter { !$0.range.isEmpty }
        .sorted { $0.range.lowerBound < $1.range.lowerBound }
    }
}

/// What a line leaves behind for the ones after it.
struct ScanState: Hashable, Sendable {
    struct Item: Hashable, Sendable {
        /// The column of its mark.
        var indent: Int
        var number: Int?
        var delimiter: Character?
        var isDone: Bool
    }

    struct Fence: Hashable, Sendable {
        var mark: UInt16
        var count: Int
        var indent: Int
        var quoteDepth: Int
        var level: Int
        var isDone: Bool
    }

    enum Before: Hashable, Sendable { case blank, text, other }

    /// The list items that a line further in belongs to, the outermost first.
    var items: [Item] = []
    /// The code block that is open.
    var fence: Fence?
    var before = Before.other
    var quoteDepth = 0
    /// The number of the last item of a numbered list.
    var lastNumber: Int?
}

extension UInt16 {
    init(ascii: Unicode.Scalar) { self = UInt16(truncatingIfNeeded: ascii.value) }

    /// A space or a tab.
    public var isBlank: Bool { self == 0x20 || self == 0x09 }
    var isLineBreak: Bool { self == 0x0A || self == 0x0D || self == 0x2029 }
    var isDigit: Bool { (0x30...0x39).contains(self) }
}
