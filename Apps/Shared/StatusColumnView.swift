import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// What the board's cards can do, shared by the Mac board and the iPhone board.
struct BoardActions {
    let projects: [Project]
    /// The Task the detail shows; its card is outlined on the Mac.
    let selectedTaskID: UUID?
    let move: (OrganaiserCore.Task.ID, Status.ID) -> Void
    /// Moves a Task into a column: a Status, or the Task's first Status of a category.
    let drop: (OrganaiserCore.Task.ID, TaskGroup) -> Void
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

    #if os(macOS)
    private static let radius = Radius.control
    private static let padding = Spacing.small
    #else
    private static let radius = Radius.large
    private static let padding: CGFloat = 10
    #endif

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

/// The card menu's "Move to" submenu: every other Status of the Task's own set.
struct MoveMenu: View {
    let task: OrganaiserCore.Task
    let statuses: [Status]
    let move: (Status.ID) -> Void

    var body: some View {
        Menu("Move to") {
            ForEach(statuses.filter { $0.id != task.statusID }) { status in
                Button(status.name) { move(status.id) }
            }
        }
    }
}

/// The note under a Completed or Canceled column about older Tasks, e.g. "3 Tasks completed more than 7
/// days ago"; nil when there are none.
func olderTasksNote(_ column: TaskGroup, of board: ViewResult) -> String? {
    let count = column.hiddenClosedCount
    guard count > 0 else { return nil }
    let closed = board.category(of: column) == .canceled ? "canceled" : "completed"
    return "\(count) \(count == 1 ? "Task" : "Tasks") \(closed) more than \(ClosedTasks.daysInWeek) days ago"
}

#if os(macOS)
/// The Mac board (prototype `.board`): columns side by side on the soft surface.
struct MacBoard: View {
    let board: ViewResult
    let actions: BoardActions
    let newTaskField: NewTaskField

    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            HStack(alignment: .top, spacing: BoardColumnStyle.columnSpacing) {
                ForEach(board.groups) { column in
                    StatusColumnView(
                        column: column,
                        board: board,
                        actions: actions,
                        newTaskField: column.id == board.newTaskGroupID ? newTaskField : nil
                    )
                }
            }
            .padding(BoardColumnStyle.boardPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(ColorRole.surface.color)
    }
}

/// One board column (prototype `.colb`): the name of its Status or category and the Task count, then its
/// Task cards. Tasks dropped on it move there.
private struct StatusColumnView: View {
    let column: TaskGroup
    let board: ViewResult
    let actions: BoardActions
    let newTaskField: NewTaskField?

    @State private var isTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: BoardColumnStyle.cardSpacing) {
            header
            if let newTaskField { newTaskField }
            ForEach(column.tasks) { task in
                TaskCard(
                    actions.cardContent(for: task, in: column, of: board),
                    isSelected: task.id == actions.selectedTaskID
                )
                .onTapGesture { actions.open(task) }
                .draggable(task.id.uuidString)
                .contextMenu {
                    Button("Open") { actions.open(task) }
                    MoveMenu(task: task, statuses: board.statuses(for: task)) { actions.move(task.id, $0) }
                    Divider()
                    Button("Delete", role: .destructive) { actions.delete(task) }
                }
            }
            if let note = olderTasksNote(column, of: board) {
                Text(note)
                    .font(TextRole.caption.font)
                    .foregroundStyle(ColorRole.textSecondary.color)
                    .padding(.horizontal, Spacing.xSmall)
            }
        }
        .padding(BoardColumnStyle.padding)
        .frame(width: BoardColumnStyle.width, alignment: .topLeading)
        .frame(minHeight: BoardColumnStyle.minHeight, alignment: .top)
        .background(
            BoardColumnStyle.background(isDropTarget: isTargeted).color,
            in: RoundedRectangle(cornerRadius: Radius.large)
        )
        .dropDestination(for: String.self) { items, _ in
            let taskIDs = items.compactMap(UUID.init(uuidString:))
            for taskID in taskIDs { actions.drop(taskID, column) }
            return !taskIDs.isEmpty
        } isTargeted: { isTargeted = $0 }
    }

    private var header: some View {
        HStack(spacing: Spacing.small) {
            Text(column.name).foregroundStyle(BoardColumnStyle.nameColor.color)
            Text("\(column.tasks.count)")
                .fontWeight(.regular)
                .monospacedDigit()
                .foregroundStyle(BoardColumnStyle.countColor.color)
            Spacer(minLength: Spacing.xSmall)
            if let subtitle = board.category(of: column).flatMap(BoardColumnStyle.subtitle(for:)) {
                Text(subtitle)
                    .fontWeight(.regular)
                    .foregroundStyle(BoardColumnStyle.countColor.color)
            }
        }
        .font(BoardColumnStyle.headerFont.font)
        .padding(.horizontal, Spacing.xSmall)
        .padding(.top, Spacing.tiny)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
#endif
