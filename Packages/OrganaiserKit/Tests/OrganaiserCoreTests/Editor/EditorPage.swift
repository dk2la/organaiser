@testable import OrganaiserCore

/// A text with a cursor, driven the way a text view drives the editor. In a string `|` is the cursor, and `‹` and `›`
/// are around a selection.
struct EditorPage {
    var editor: MarkdownEditor
    /// What the last key did; nil when it did nothing.
    private(set) var lastEdit: TextEdit?

    init(_ marked: String, hasTitle: Bool = false) {
        var text = ""
        var (start, end): (Int?, Int?) = (nil, nil)
        for character in marked {
            switch character {
            case "|":
                start = text.utf16.count
                end = start
            case "‹": start = text.utf16.count
            case "›": end = text.utf16.count
            default: text.append(character)
            }
        }
        editor = MarkdownEditor(text, hasTitle: hasTitle)
        let count = text.utf16.count
        editor.select((start ?? count)..<(end ?? count))
    }

    /// The text with the cursor or the selection.
    var shown: String {
        let (text, selection) = (editor.document, editor.selection)
        let before = text.string(0..<selection.lowerBound)
        let after = text.string(selection.upperBound..<text.units.count)
        return selection.isEmpty ? before + "|" + after : before + "‹" + text.string(selection) + "›" + after
    }

    mutating func press(_ keys: EditorKey...) {
        for key in keys { make(editor.edit(for: key)) }
    }

    /// Letter by letter, as the user does.
    mutating func type(_ text: String) {
        for character in text { press(character.isNewline ? .return : .text(String(character))) }
    }

    mutating func choose(_ name: String) {
        make(editor.menu?.hits.first { $0.name == name }.flatMap { editor.choose($0) })
    }

    mutating func moveInMenu(by step: Int) { editor.moveInMenu(by: step) }
    mutating func closeMenu() { editor.closeMenu() }

    /// Puts the cursor to the right or the left of where it is.
    mutating func move(_ steps: Int) {
        for _ in 0..<abs(steps) {
            let place = editor.selection.lowerBound
            let next = steps > 0 ? editor.document.place(after: place) : editor.document.place(before: place)
            editor.select(next..<next)
        }
    }

    private mutating func make(_ edit: TextEdit?) {
        lastEdit = edit
        guard let edit else { return }
        editor.replace(edit.range, with: Array(edit.text.utf16))
        editor.select(edit.selection)
        editor.finish(edit)
    }
}

extension MarkdownDocument {
    /// What the user sees, one string a line, with a word for what each line is.
    var described: [String] {
        lines.indices.filter { isReachable($0) }.map { index in
            let line = lines[index]
            let kind = switch line.kind {
            case .title: "title"
            case .text: "text"
            case .heading(let level): "h\(level)"
            case .bullet: "•"
            case .numbered(let number, let delimiter): "\(number)\(delimiter)"
            case .checkbox(let isDone): isDone ? "[x]" : "[ ]"
            case .rule: "rule"
            case .code: "code"
            case .fence: "empty code"
            }
            let depth = String(repeating: ">", count: line.quoteDepth) + String(repeating: "→", count: line.level)
            return depth + kind + ": " + shownText(in: line.content)
        }
    }

    /// The formatted texts of a line.
    func formats(in index: Int) -> [String] {
        spans(in: index).map { "\($0.kind): " + shownText(in: $0.content) }
    }
}
