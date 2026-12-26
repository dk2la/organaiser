import OrganaiserCore
import SwiftUI

extension NSAttributedString.Key {
    /// On characters that are Markdown and not shown; the value is a `HiddenMark`.
    static let hiddenMark = NSAttributedString.Key("OrganaiserHiddenMark")
}

enum HiddenMark: Int {
    /// Takes no room.
    case gone = 1
    /// The backtick next to code: it is the space between the text and the edge of its background.
    case margin = 2

    /// `#ed code`, left and right.
    static let marginWidth: CGFloat = 4
}

/// The text that the view shows and what the editor knows about it. The view, its layout and its styling share it, all
/// on the main thread.
final class EditorPage {
    var editor: MarkdownEditor
    var measures: EditorMeasures
    var document: MarkdownDocument { _read { yield editor.document } }

    init(hasTitle: Bool, measures: EditorMeasures) {
        editor = MarkdownEditor(hasTitle: hasTitle)
        self.measures = measures
    }

    func line(_ index: Int) -> EditorLine { EditorLine(index, in: document, measures) }

    func style(ofLine index: Int) -> EditorLineStyle { EditorLineStyle(document.lines[index], measures) }
}

/// Follows every change of the text: tells the editor and sets the lines that look different now.
@MainActor
final class EditorStyling: NSObject, @preconcurrency NSTextStorageDelegate {
    private let page: EditorPage
    /// Whether the editor has the new text already.
    var isShowingNewText = false
    /// Hears of every change of the text before the editor does, whoever makes it: where it is, and what is there
    /// before and after it.
    var willReplace: ((_ start: Int, _ old: [UInt16], _ new: [UInt16]) -> Void)?

    init(page: EditorPage) { self.page = page }

    func textStorage(
        _ storage: NSTextStorage, willProcessEditing mask: TextStorageEditActions, range: NSRange,
        changeInLength delta: Int
    ) {
        guard mask.contains(.editedCharacters) else { return }
        guard !isShowingNewText else { return style(page.document.lines.indices, in: storage) }
        var new = [unichar](repeating: 0, count: range.length)
        storage.mutableString.getCharacters(&new, range: range)
        let old = range.location..<(range.location + range.length - delta)
        willReplace?(range.location, Array(page.document.units[old]), new)
        style(page.editor.replace(old, with: new), in: storage)
    }

    /// The measures are others now.
    func styleAgain(_ storage: NSTextStorage) {
        storage.beginEditing()
        style(page.document.lines.indices, in: storage)
        storage.endEditing()
    }

    /// Adds to what is there instead of replacing it: a word that an input method is composing keeps its underline.
    private func style(_ indices: Range<Int>, in storage: NSTextStorage) {
        let lines = page.document.lines[indices]
        guard let start = lines.first?.start, let end = lines.last?.next, start < end else { return }
        for key in Self.ownKeys { storage.removeAttribute(key, range: NSRange(start..<end)) }
        for index in indices {
            let line = page.document.lines[index]
            guard line.next > line.start else { continue }
            storage.addAttributes(attributes(ofLine: index), range: NSRange(line.start..<line.next))
            style(line.spans, of: line, in: storage)
            for hidden in page.document.hiddenRanges(in: index) {
                storage.addAttribute(.hiddenMark, value: HiddenMark.gone.rawValue, range: NSRange(hidden))
            }
            for span in line.spans where span.kind == .code {
                for place in [span.content.lowerBound - 1, span.content.upperBound] {
                    let mark = NSRange(location: line.start + place, length: 1)
                    storage.addAttribute(.hiddenMark, value: HiddenMark.margin.rawValue, range: mark)
                }
            }
        }
    }

    private static let ownKeys: [NSAttributedString.Key] = [.hiddenMark, .tracking, .link]

    /// How the text of a line is set, without what is formatted in it.
    func attributes(ofLine index: Int) -> [NSAttributedString.Key: Any] {
        let line = page.line(index)
        var result: [NSAttributedString.Key: Any] = [
            .font: line.style.font.platformFont, .foregroundColor: Self.color(line.style.color),
            .paragraphStyle: paragraph(for: line)
        ]
        if line.style.tracking != 0 { result[.tracking] = line.style.tracking }
        return result
    }

    private func style(_ spans: [InlineSpan], of line: MarkdownLine, in storage: NSTextStorage) {
        let outerFirst = spans.sorted {
            ($0.range.lowerBound, -$0.range.upperBound) < ($1.range.lowerBound, -$1.range.upperBound)
        }
        for span in outerFirst {
            var font = EditorLineStyle(line, page.measures).font
            let around = outerFirst.filter { $0.range.clamped(to: span.range) == span.range }.map(\.kind)
            if around.contains(.bold) { font = font.bolder }
            if around.contains(.italic) { font.isItalic = true }
            if around.contains(.code) { font = font.inlineCode }
            var attributes: [NSAttributedString.Key: Any] = [.font: font.platformFont]
            if case .link(let address) = span.kind, let url = URL(string: address) {
                #if canImport(AppKit)
                attributes[.link] = url
                #else
                // UIKit would do things of its own with a link in a text that can be edited.
                attributes[.foregroundColor] = Self.color(.accent)
                #endif
            }
            let range = span.kind == .code ? span.range : span.content
            storage.addAttributes(
                attributes, range: NSRange(location: line.start + range.lowerBound, length: range.count))
        }
    }

    // MARK: Made once

    nonisolated(unsafe) private static var colors: [ColorRole: PlatformColor] = [:]

    /// On the main thread only, as the layout of text.
    nonisolated static func color(_ role: ColorRole) -> PlatformColor {
        if let color = colors[role] { return color }
        let color = PlatformColor(role.color)
        colors[role] = color
        return color
    }

    private struct ParagraphKey: Hashable { let indent: CGFloat, trailing: CGFloat }
    private var paragraphs: [ParagraphKey: NSParagraphStyle] = [:]

    private func paragraph(for line: EditorLine) -> NSParagraphStyle {
        let key = ParagraphKey(indent: line.indent, trailing: line.trailing)
        if let style = paragraphs[key] { return style }
        let style = NSMutableParagraphStyle()
        (style.firstLineHeadIndent, style.headIndent, style.tailIndent) = (key.indent, key.indent, -key.trailing)
        style.lineBreakStrategy = []
        // Four characters of code.
        style.tabStops = []
        style.defaultTabInterval = 32
        paragraphs[key] = style
        return style
    }
}
