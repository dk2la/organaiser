import OrganaiserDesign
import SwiftUI

/// Renders Markdown text: headings, bullet and numbered lists, task list items, quotes, code blocks,
/// rules and paragraphs, with inline styles (bold, italic, code, links) inside each block.
struct MarkdownView: View {
    let markdown: String
    /// Leaves clicks to what is behind the text, except in blocks with links. The text cannot be selected then.
    var letsClicksThrough = false

    var body: some View {
        if letsClicksThrough {
            blocks
        } else {
            blocks.textSelection(.enabled)
        }
    }

    private var blocks: some View {
        VStack(alignment: .leading, spacing: MarkdownStyle.blockSpacing) {
            ForEach(Array(MarkdownBlock.parse(markdown).enumerated()), id: \.offset) { _, block in
                view(for: block)
                    .fixedSize(horizontal: false, vertical: true)  // Never cut off with "…".
                    .allowsHitTesting(!letsClicksThrough || hasLink(block))
            }
        }
        .lineSpacing(MarkdownStyle.lineSpacing)
    }

    @ViewBuilder
    private func view(for block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            styled(Text(inline(text)), as: .heading(level: level))
                .padding(.top, Spacing.xSmall)
        case .paragraph(let text):
            styled(Text(inline(text)), as: .paragraph)
        case .listItem(let marker, let indent, let text):
            HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                Text(marker).monospacedDigit()
                Text(inline(text))
            }
            .font(MarkdownStyle.text(for: .listItem).font.font)
            .foregroundStyle(MarkdownStyle.text(for: .listItem).color.color)
            .padding(.leading, CGFloat(indent) * MarkdownStyle.listIndent)
        case .quote(let text):
            styled(Text(inline(text)), as: .quote)
                .padding(.leading, MarkdownStyle.quoteInset)
                .overlay(alignment: .leading) {
                    Rectangle().fill(MarkdownStyle.quoteBar.color).frame(width: MarkdownStyle.quoteBarWidth)
                }
        case .code(let text):
            styled(Text(text), as: .code)
                .padding(Spacing.medium)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    MarkdownStyle.codeBackground.color,
                    in: RoundedRectangle(cornerRadius: MarkdownStyle.codeRadius)
                )
        case .rule:
            Divider()
        }
    }

    private func hasLink(_ block: MarkdownBlock) -> Bool {
        switch block {
        case .heading(_, let text), .paragraph(let text), .listItem(_, _, let text), .quote(let text):
            inline(text).runs.contains { $0.link != nil }
        case .code, .rule:
            false
        }
    }

    /// `text` in the design layer's style for `element`.
    private func styled(_ text: Text, as element: MarkdownElement) -> some View {
        let style = MarkdownStyle.text(for: element)
        return text
            .font(style.font.font)
            .italic(style.isItalic)
            .foregroundStyle(style.color.color)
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
