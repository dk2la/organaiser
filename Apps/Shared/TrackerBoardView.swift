import OrganaiserCore
import SwiftUI

/// The Tracker board: a field to create a Task and one column per Status.
struct TrackerBoardView: View {
    @State private var model: TrackerBoardModel
    /// The Task whose detail view is open.
    @State private var openTask: TaskSelection?
    private let commands: CommandLayer

    init(commands: CommandLayer) {
        _model = State(initialValue: TrackerBoardModel(commands: commands))
        self.commands = commands
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            newTaskField
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    if let board = model.board {
                        ForEach(board.columns) { column in
                            StatusColumnView(column: column, board: board) { task in
                                openTask = TaskSelection(id: task.id)
                            }
                        }
                    }
                }
                .padding(.bottom)
            }
        }
        .padding()
        .navigationTitle("Tracker")
        .sheet(item: $openTask) { selection in
            TaskDetailView(commands: commands, taskID: selection.id)
        }
        .task {
            await model.refresh()
            await model.followUpdates()
        }
    }

    private var newTaskField: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                TextField("New Task", text: $model.newTaskTitle)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { _Concurrency.Task { await model.createTask() } }
                    .onChange(of: model.newTaskTitle) { model.errorMessage = nil }
                Button("Add Task") { _Concurrency.Task { await model.createTask() } }
                    .keyboardShortcut(.defaultAction)
            }
            if let message = model.errorMessage {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.red)
            }
        }
    }
}

/// One board column: a Status and its Tasks.
private struct StatusColumnView: View {
    let column: BoardColumn
    let board: Board
    let open: (OrganaiserCore.Task) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(column.status.name).font(.headline)
                Spacer()
                Text("\(column.tasks.count)").foregroundStyle(.secondary)
            }
            ForEach(column.tasks) { task in
                Button { open(task) } label: {
                    TaskCardView(task: task, deadlineMark: board.deadlineMark(for: task))
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: 240, alignment: .topLeading)
        .frame(minHeight: 200, alignment: .top)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Identifies the Task whose detail view is open.
private struct TaskSelection: Identifiable {
    let id: UUID
}

/// A Task on the board: its Task key, priority, title and Deadline, marked when overdue or due soon.
private struct TaskCardView: View {
    let task: OrganaiserCore.Task
    let deadlineMark: DeadlineMark?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(task.key.description)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Spacer()
                if let priority = task.priority {
                    PriorityBadge(priority: priority)
                }
            }
            Text(task.title)
                .multilineTextAlignment(.leading)
            if let deadline = task.deadline {
                DeadlineLabel(deadline: deadline, mark: deadlineMark)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            if let deadlineMark {
                RoundedRectangle(cornerRadius: 8).strokeBorder(deadlineMark.color, lineWidth: 1.5)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 8))
    }
}

/// The priority of a Task as a small colored label.
private struct PriorityBadge: View {
    let priority: Priority

    var body: some View {
        Text(priority.name)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .foregroundStyle(color)
            .background(color.opacity(0.15), in: Capsule())
    }

    private var color: Color {
        switch priority {
        case .low: .blue
        case .medium: .orange
        case .high: .red
        }
    }
}

/// The Deadline day; says "Overdue" or "Due soon" when it is marked.
private struct DeadlineLabel: View {
    let deadline: Day
    let mark: DeadlineMark?

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: mark == .overdue ? "exclamationmark.circle.fill" : "flag")
            Text(deadline.start(in: .current), format: .dateTime.day().month(.abbreviated))
            if let mark {
                Text(mark == .overdue ? "Overdue" : "Due soon").fontWeight(.semibold)
            }
        }
        .font(.caption)
        .foregroundStyle(mark?.color ?? .secondary)
    }
}

private extension DeadlineMark {
    var color: Color {
        switch self {
        case .overdue: .red
        case .dueSoon: .orange
        }
    }
}
