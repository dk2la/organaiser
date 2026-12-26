import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Tasks and Events found in a Note, one row each, and the fields of the one that is edited.
struct NoteFindingRows: View {
    let found: NoteFindingsModel
    /// The Project of the Note: a Task says its own only when that is another one.
    let projectKey: String?
    /// The row the keys act on.
    let highlightedID: NoteFindingsModel.Row.ID?
    /// A click: adds it, or opens one that is added.
    let choose: (NoteFindingsModel.Row) -> Void
    let dismiss: (NoteFindingsModel.Row) -> Void

    var body: some View {
        ForEach(found.rows) { row in
            if row.id == found.editedID {
                NoteFindingEditor(found: found)
            } else {
                rowView(row)
            }
        }
    }

    private func rowView(_ row: NoteFindingsModel.Row) -> some View {
        let content = NoteFindingContent(row, noteProjectKey: projectKey, days: .current())
        return NoteFindingRow(content, isHighlighted: row.id == highlightedID) {
            if !row.isAdded {
                IconButton("Edit", systemImage: "pencil") { found.startEditing(row.id) }
                IconButton("Dismiss", systemImage: "xmark") { dismiss(row) }
            }
        }
        .onTapGesture { choose(row) }
        .contextMenu {
            Button(row.isAdded ? "Open" : "Add") { choose(row) }
            if !row.isAdded {
                Button("Edit") { found.startEditing(row.id) }
                Button("Dismiss") { dismiss(row) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(row.isAdded ? "Opens it" : "Adds it")
        .accessibilityAction { choose(row) }
        .id(row.id)
    }
}
