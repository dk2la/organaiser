import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// What the board's cards can do.
struct BoardActions {
    let projects: [Project]
    let move: (OrganaiserCore.Task.ID, Status.ID) -> Void
    let open: (OrganaiserCore.Task) -> Void
    let delete: (OrganaiserCore.Task) -> Void

    /// What `task`'s card shows in `column`: its Status too when the column stands for a whole category.
    func cardContent(for task: OrganaiserCore.Task, in column: TaskGroup, of board: ViewResult) -> TaskCardContent {
        TaskCardContent(
            task: task,
            status: board.status(of: task),
            project: task.projectID.flatMap { id in projects.first { $0.id == id } },
            on: RelativeDays(today: board.today, timeZone: .current, locale: .current),
            showsStatus: board.status(of: column) == nil
        )
    }
}

/// The "+ New Task" field at the top of the first Backlog column (prototype `.colb input`, `.pnew`): dashed, on
/// the new-field color. Return creates the Task; an error shows under it.
struct NewTaskField: View {
    @Bindable var model: TrackerBoardModel
    var isFocused: FocusState<Bool>.Binding

    private static let radius = Radius.large
    private static let padding: CGFloat = 10

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            TextField(placeholder, text: $model.newTaskTitle)
                .textFieldStyle(.plain)
                .focused(isFocused)
                .onSubmit { _Concurrency.Task { await model.createTask() } }
                .onChange(of: model.newTaskTitle) { model.errorMessage = nil }
                .padding(Self.padding)
                .background(ColorRole.fieldNew.color, in: RoundedRectangle(cornerRadius: Self.radius))
                .overlay {
                    RoundedRectangle(cornerRadius: Self.radius)
                        .strokeBorder(ColorRole.fieldBorderDashed.color, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
            if let message = model.errorMessage {
                Text(message)
                    .font(TextRole.caption.font)
                    .foregroundStyle(ColorRole.danger.color)
            }
        }
    }

    private var placeholder: String {
        model.newTaskProjectKey.map { "+ New Task in \($0) (Return)" } ?? "+ New Task (Return)"
    }
}
