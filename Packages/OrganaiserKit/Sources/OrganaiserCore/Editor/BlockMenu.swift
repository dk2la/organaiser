/// The menu that `/` opens in an empty block, to choose what it becomes. What is typed after the `/` filters it, in
/// English and in Russian. On the iPhone a button opens it too, also for blocks that are written already.
public struct BlockMenu: Hashable, Sendable {
    public struct Entry: Hashable, Sendable, Identifiable {
        public let name: String
        /// What to type for it instead of using the menu.
        public let mark: String
        /// Russian words for it, which are not shown.
        let words: String
        /// What the block starts with in Markdown; nil for code.
        let start: String?

        public var id: String { name }

        public var isListItem: Bool { ["-", "1.", "[]"].contains(mark) }
    }

    public static let entries = [
        Entry(name: "Text", mark: "", words: "текст", start: ""),
        Entry(name: "Heading", mark: "#", words: "заголовок", start: "# "),
        Entry(name: "Subheading", mark: "##", words: "подзаголовок", start: "## "),
        Entry(name: "Bullet list", mark: "-", words: "список", start: "- "),
        Entry(name: "Numbered list", mark: "1.", words: "нумерованный", start: "1. "),
        Entry(name: "Checkbox", mark: "[]", words: "чекбокс", start: "- [ ] "),
        Entry(name: "Quote", mark: ">", words: "цитата", start: "> "),
        Entry(name: "Code", mark: "```", words: "код", start: nil)
    ]

    public private(set) var hits: [Entry]
    /// The highlighted one of `hits`.
    public private(set) var index: Int

    init(query: String, index: Int = 0) {
        let query = query.lowercased()
        hits = query.isEmpty ? Self.entries : Self.entries.filter {
            $0.name.lowercased().contains(query) || $0.words.contains(query)
        }
        self.index = max(0, min(index, hits.count - 1))
    }

    /// From the last entry down to the first one, and back.
    mutating func move(by step: Int) {
        guard !hits.isEmpty else { return }
        index = (index + step + hits.count) % hits.count
    }
}

extension MarkdownDocument {
    /// What is typed after a `/` that is alone in its block; nil when the line is something else.
    func menuQuery(at cursor: Int) -> String? {
        let index = line(at: cursor)
        let text = string(lines[index].content)
        guard text.hasPrefix("/"), !text.contains(where: \.isWhitespace) else { return nil }
        switch lines[index].kind {
        case .title: return nil
        // In code a slash may start a line of a script.
        case .code where codeBlock(at: index)?.content.count != 1: return nil
        default: return String(text.dropFirst())
        }
    }

    /// Makes the block at the cursor what was chosen, without the `/`.
    func turning(at cursor: Int, into entry: BlockMenu.Entry) -> TextEdit? {
        let index = line(at: cursor)
        let line = lines[index]
        var range = line.range
        if let block = codeBlock(at: index) {
            range = lines[block.opening].start..<lines[block.closing ?? index].end
        }
        guard var start = entry.start else {
            let lineBreak = lineBreak(at: index)
            return TextEdit(
                range, "```" + lineBreak + lineBreak + "```", cursor: range.lowerBound + 3 + lineBreak.utf16.count)
        }
        if entry.mark == "1.", index > 0, case .numbered(let number, let delimiter) = lines[index - 1].kind {
            start = "\(number + 1)\(delimiter) "
        }
        if line.level > 0, entry.isListItem {
            start = String(string(line.start..<line.contentStart).prefix { $0 == " " || $0 == "\t" }) + start
        }
        return TextEdit(range, start, cursor: range.lowerBound + start.utf16.count)
    }
}
