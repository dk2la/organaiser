import OrganaiserDesign
import SwiftUI

/// The description of a Task or an epic. It is written like the text of a Note and looks formatted also while the user
/// is in it. Whoever shows it saves the text when the field is left.
struct DescriptionEditor<Field: Hashable>: View {
    @Binding var text: String
    let focus: FocusState<Field?>.Binding
    let field: Field
    #if os(iOS)
    /// Whether the cursor is in the text.
    @State private var isWriting = false
    @State private var wantsCursor = false
    #endif

    var body: some View {
        #if os(macOS)
        NoteTextEditor(description: text, wantsCursor: false, actions: NoteTextEditor.Actions(
            type: { text = $0 }, begin: {}, end: {}, escape: { focus.wrappedValue = nil }, cursorIsPlaced: {}))
            .focused(focus, equals: field)
        #else
        // SwiftUI does not give the keyboard to a text view of UIKit, nor hears that it has it.
        NoteTextEditor(description: text, wantsCursor: wantsCursor, actions: NoteTextEditor.Actions(
            type: { text = $0 }, begin: begin, end: end, escape: {}, cursorIsPlaced: { wantsCursor = false }))
            .focused(focus, equals: field)
            .onChange(of: focus.wrappedValue) { wantsCursor = focus.wrappedValue == field && !isWriting }
        #endif
    }

    #if os(iOS)
    private func begin() {
        isWriting = true
        if focus.wrappedValue != field { focus.wrappedValue = field }
    }

    private func end() {
        isWriting = false
        // Another field may have taken the keyboard, which the focus says a moment later.
        DispatchQueue.main.async {
            if !isWriting, focus.wrappedValue == field { focus.wrappedValue = nil }
        }
    }
    #endif
}
