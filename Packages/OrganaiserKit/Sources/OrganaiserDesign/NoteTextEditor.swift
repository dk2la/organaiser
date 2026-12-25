import SwiftUI

/// The text of a Note or a description, written in place. What is stored is Markdown; on the Mac it looks formatted
/// while it is written. It grows with the text and is meant for a page that scrolls.
public struct NoteTextEditor: View {
    /// What the user does in the text.
    public struct Actions {
        let type: @MainActor (String) -> Void
        let begin: @MainActor () -> Void
        let end: @MainActor () -> Void
        let escape: @MainActor () -> Void
        let cursorIsPlaced: @MainActor () -> Void

        /// - Parameters:
        ///   - begin: the cursor is in the text.
        ///   - end: the cursor left the text, also with Escape.
        ///   - escape: Escape was pressed.
        ///   - cursorIsPlaced: what `wantsCursor` asked for is done.
        public init(
            type: @escaping @MainActor (String) -> Void, begin: @escaping @MainActor () -> Void,
            end: @escaping @MainActor () -> Void, escape: @escaping @MainActor () -> Void,
            cursorIsPlaced: @escaping @MainActor () -> Void
        ) {
            self.type = type
            self.begin = begin
            self.end = end
            self.escape = escape
            self.cursorIsPlaced = cursorIsPlaced
        }
    }

    private let text: String
    private let wantsCursor: Bool
    private let actions: Actions
    #if canImport(AppKit)
    private var kind = EditorKind.note
    #else
    private let style = NoteStyle.for(.current)
    #endif

    /// A Note, whose first line is its title.
    public init(text: String, wantsCursor: Bool, actions: Actions) {
        self.text = text
        self.wantsCursor = wantsCursor
        self.actions = actions
    }

    #if canImport(AppKit)
    /// The description of a Task or an epic, which has no title in it.
    public init(description: String, wantsCursor: Bool, actions: Actions) {
        self.init(text: description, wantsCursor: wantsCursor, actions: actions)
        kind = .description
    }

    /// For what sees the keys of a window before the text does: whether Escape closes something of the text first, the
    /// menu of blocks or the field for a link.
    public static func needsEscape(in window: NSWindow) -> Bool { EditorPanel.shown?.isShown(in: window) == true }

    /// Whether Tab changes the text with the cursor, by moving an item of a list, instead of leaving it.
    public static func needsTab(in window: NSWindow, back: Bool) -> Bool {
        (window.firstResponder as? NoteTextView)?.usesTab(back: back) == true
    }
    #endif

    public var body: some View {
        #if canImport(AppKit)
        NoteTextRepresentable(kind: kind, text: text, wantsCursor: wantsCursor, actions: actions)
        #else
        NoteTextRepresentable(text: text, wantsCursor: wantsCursor, actions: actions)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text("Start writing")
                        .font(style.titleFont.font)
                        .foregroundStyle(ColorRole.textQuaternary.color)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        #endif
    }
}

#if canImport(AppKit)
private struct NoteTextRepresentable: NSViewRepresentable {
    let kind: EditorKind
    let text: String
    let wantsCursor: Bool
    let actions: NoteTextEditor.Actions

    func makeNSView(context: Context) -> NoteTextView { NoteTextView.make(kind) }

    func updateNSView(_ view: NoteTextView, context: Context) {
        view.actions = actions
        view.show(text)
        view.wantsCursor = wantsCursor
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NoteTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return CGSize(width: width, height: nsView.height(for: width))
    }
}
#else
private struct NoteTextRepresentable: UIViewRepresentable {
    let text: String
    let wantsCursor: Bool
    let actions: NoteTextEditor.Actions

    func makeUIView(context: Context) -> NoteTextView { NoteTextView() }

    func updateUIView(_ view: NoteTextView, context: Context) {
        view.actions = actions
        view.show(text)
        view.wantsCursor = wantsCursor
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: NoteTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let fitting = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: max(fitting.height.rounded(.up), NoteStyle.minimumTextHeight))
    }
}
#endif
