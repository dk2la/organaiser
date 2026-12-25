#if os(macOS)
import OrganaiserDesign
import SwiftUI

/// The description of a Task or an epic. It is written like the text of a Note and looks formatted also while the user
/// is in it. Whoever shows it saves the text when the field is left.
struct DescriptionEditor<Field: Hashable>: View {
    @Binding var text: String
    let focus: FocusState<Field?>.Binding
    let field: Field

    var body: some View {
        NoteTextEditor(description: text, wantsCursor: false, actions: NoteTextEditor.Actions(
            type: { text = $0 }, begin: {}, end: {}, escape: { focus.wrappedValue = nil }, cursorIsPlaced: {}))
            .focused(focus, equals: field)
    }
}
#endif
