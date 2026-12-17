import Foundation
import OrganaiserCore
import SwiftUI

/// The Tracker board: a field to create a Task and one column per Status,
/// filtered by Project or by untriaged Tasks, with a way to the Projects.
struct TrackerBoardView: View {
    @State private var model: TrackerBoardModel
    @State private var isEditingStatuses = false

    init(commands: CommandLayer) {
        _model = State(initialValue: TrackerBoardModel(commands: commands))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            newTaskField
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(model.board?.columns ?? []) { column in
                        StatusColumnView(
                            column: column,
                            statuses: model.board?.columns.map(\.status) ?? [],
                            move: { taskID, statusID in _Concurrency.Task { await model.move(taskID, to: statusID) } }
                        )
                    }
                }
                .padding(.bottom)
            }
        }
        .padding()
        .navigationTitle("Tracker")
        .toolbar {
            ToolbarItem {
                Picker("Show", selection: $model.filter) {
                    Text("All Tasks").tag(BoardFilter.allTasks)
                    Text("Untriaged").tag(BoardFilter.untriaged)
                    if !model.projects.isEmpty {
                        Divider()
                        ForEach(model.projects) { project in
                            Text("\(project.name) (\(project.key))").tag(BoardFilter.project(key: project.key))
                        }
                    }
                }
                .pickerStyle(.menu)
            }
            ToolbarItem {
                NavigationLink {
                    ProjectListView(commands: model.commands)
                } label: {
                    Label("Projects", systemImage: "folder")
                }
            }
            ToolbarItem {
                Button("Edit Statuses", systemImage: "slider.horizontal.3") { isEditingStatuses = true }
            }
        }
        .sheet(isPresented: $isEditingStatuses) {
            _Concurrency.Task { await model.refresh() }
        } content: {
            StatusEditorView(commands: model.commands)
        }
        .task {
            await model.refresh()
            await model.followUpdates()
        }
    }

    private var newTaskField: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                TextField(model.newTaskProjectKey.map { "New Task in \($0)" } ?? "New Task", text: $model.newTaskTitle)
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

/// One board column: a Status and its Tasks. Tasks dropped on it move to its Status.
private struct StatusColumnView: View {
    let column: BoardColumn
    /// All Statuses in board order, for the cards' "Move to" menu.
    let statuses: [Status]
    let move: (OrganaiserCore.Task.ID, Status.ID) -> Void

    @State private var isTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(column.status.name).font(.headline)
                Spacer()
                Text("\(column.tasks.count)").foregroundStyle(.secondary)
            }
            ForEach(column.tasks) { task in
                TaskCardView(task: task)
                    .draggable(task.id.uuidString)
                    .contextMenu { moveMenu(for: task) }
            }
            if column.olderTaskCount > 0 {
                Text(olderTasksNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: 240, alignment: .topLeading)
        .frame(minHeight: 200, alignment: .top)
        .background(
            isTargeted ? AnyShapeStyle(.tint.opacity(0.15)) : AnyShapeStyle(.quaternary.opacity(0.5)),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .dropDestination(for: String.self) { items, _ in
            let taskIDs = items.compactMap(UUID.init(uuidString:))
            for taskID in taskIDs { move(taskID, column.status.id) }
            return !taskIDs.isEmpty
        } isTargeted: { isTargeted = $0 }
    }

    private var olderTasksNote: String {
        let count = column.olderTaskCount
        return "\(count) \(count == 1 ? "Task" : "Tasks") completed more than \(Board.recentlyDoneDays) days ago"
    }

    @ViewBuilder
    private func moveMenu(for task: OrganaiserCore.Task) -> some View {
        Menu("Move to") {
            ForEach(statuses.filter { $0.id != task.statusID }) { status in
                Button(status.name) { move(task.id, status.id) }
            }
        }
    }
}

/// A Task on the board: its Task key and title.
struct TaskCardView: View {
    let task: OrganaiserCore.Task

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(task.key.description)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
            Text(task.title)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.background, in: RoundedRectangle(cornerRadius: 8))
    }
}
