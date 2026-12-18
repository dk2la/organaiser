import SwiftUI

/// Renders Markdown text: headings, bullet and numbered lists, task list items, quotes, code blocks,
/// rules and paragraphs, with inline styles (bold, italic, code, links) inside each block.
struct MarkdownView: View {
    let markdown: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(MarkdownBlock.parse(markdown).enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func view(for block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(inline(text))
                .font(level == 1 ? .title : level == 2 ? .title2 : .title3)
                .bold()
                .padding(.top, 4)
        case .paragraph(let text):
            Text(inline(text))
        case .listItem(let marker, let indent, let text):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(marker).monospacedDigit()
                Text(inline(text))
            }
            .padding(.leading, CGFloat(indent) * 16)
        case .quote(let text):
            Text(inline(text))
                .italic()
                .foregroundStyle(.secondary)
                .padding(.leading, 10)
                .overlay(alignment: .leading) {
                    Rectangle().fill(.tertiary).frame(width: 3)
                }
        case .code(let text):
            Text(text)
                .font(.body.monospaced())
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
        case .rule:
            Divider()
        }
    }

    private func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

/// One block of a Markdown document, as `MarkdownView` shows it.
enum MarkdownBlock: Equatable {
    case heading(level: Int, text: String)
    case paragraph(String)
    /// A list item; `marker` is "•", "1." or a check box, `indent` the nesting level.
    case listItem(marker: String, indent: Int, text: String)
    case quote(String)
    case code(String)
    case rule

    /// Splits `markdown` into blocks. Consecutive plain lines form one paragraph.
    static func parse(_ markdown: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var code: [String]?

        func flushParagraph() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))) }
            paragraph = []
        }

        for line in markdown.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if let lines = code {
                    blocks.append(.code(lines.joined(separator: "\n")))
                    code = nil
                } else {
                    flushParagraph()
                    code = []
                }
                continue
            }
            if code != nil {
                code?.append(line)
                continue
            }
            if let lineBlock = block(line: line, trimmed: trimmed) {
                flushParagraph()
                if let lineBlock { blocks.append(lineBlock) }
            } else {
                paragraph.append(trimmed)
            }
        }
        if let lines = code { blocks.append(.code(lines.joined(separator: "\n"))) }
        flushParagraph()
        return blocks
    }

    /// The block a single line starts: `.some(nil)` for a blank line (ends a paragraph),
    /// nil for a plain line that belongs to a paragraph.
    private static func block(line: String, trimmed: String) -> MarkdownBlock?? {
        if trimmed.isEmpty { return .some(nil) }
        if ["---", "***", "___"].contains(trimmed) { return .rule }
        let hashes = trimmed.prefix { $0 == "#" }.count
        if (1...6).contains(hashes), trimmed.dropFirst(hashes).first == " " {
            return .heading(level: hashes, text: String(trimmed.dropFirst(hashes + 1)))
        }
        if trimmed.hasPrefix("> ") || trimmed == ">" {
            return .quote(String(trimmed.dropFirst(trimmed == ">" ? 1 : 2)))
        }
        let indent = line.prefix { $0 == " " || $0 == "\t" }.count / 2
        for bullet in ["- ", "* ", "+ "] where trimmed.hasPrefix(bullet) {
            let text = String(trimmed.dropFirst(2))
            if text.hasPrefix("[ ] ") { return .listItem(marker: "☐", indent: indent, text: String(text.dropFirst(4))) }
            if text.lowercased().hasPrefix("[x] ") {
                return .listItem(marker: "☑", indent: indent, text: String(text.dropFirst(4)))
            }
            return .listItem(marker: "•", indent: indent, text: text)
        }
        let digits = trimmed.prefix { $0.isNumber }
        if !digits.isEmpty, trimmed.dropFirst(digits.count).hasPrefix(". ") {
            return .listItem(marker: "\(digits).", indent: indent, text: String(trimmed.dropFirst(digits.count + 2)))
        }
        return nil
    }
}
