import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Tasks found by the Tracker's search, as the shared Task cards with their Status pill and earlier
/// Task keys. Selecting one opens it.
struct TaskSearchResultsView: View {
    let model: TaskSearchModel
    let open: (OrganaiserCore.Task.ID) -> Void

    var body: some View {
        if let message = model.errorMessage {
            Text(message)
                .foregroundStyle(ColorRole.danger.color)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.results.isEmpty {
            ContentUnavailableView.search(text: model.text)
        } else {
            let days = RelativeDays.current()
            ScrollView {
                LazyVStack(spacing: Spacing.small) {
                    ForEach(model.results) { result in
                        Button {
                            open(result.task.id)
                        } label: {
                            TaskCard(TaskCardContent(
                                task: result.task,
                                status: result.status,
                                project: result.project,
                                on: days,
                                showsStatus: true
                            ))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(Spacing.large)
            }
            .background(ColorRole.surface.color)
        }
    }
}
