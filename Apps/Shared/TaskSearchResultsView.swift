import OrganaiserCore
import SwiftUI

/// The Tasks found by the Tracker's search: Task key, title, Status and Project. Selecting one opens it.
struct TaskSearchResultsView: View {
    let model: TaskSearchModel
    let open: (OrganaiserCore.Task.ID) -> Void

    var body: some View {
        if let message = model.errorMessage {
            Text(message)
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.results.isEmpty {
            ContentUnavailableView.search(text: model.text)
        } else {
            List(model.results) { result in
                Button {
                    open(result.task.id)
                } label: {
                    TaskSearchResultRow(result: result)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// One search result: key and title, then Status and Project.
private struct TaskSearchResultRow: View {
    let result: TaskSearchResult

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(result.task.key.description)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Text(result.task.title)
            }
            HStack(spacing: 12) {
                Label(result.status.name, systemImage: "circle.dotted")
                Label(result.project.map { "\($0.name) (\($0.key))" } ?? "No Project", systemImage: "folder")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
