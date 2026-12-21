import Foundation
import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Tracker board: a field to create a Task and one column per Status,
/// filtered by Project or by untriaged Tasks, with a way to the Projects. Its search field finds any
/// Task (including old completed ones) and shows the results instead of the columns.
struct TrackerBoardView: View {
    @State private var model: TrackerBoardModel
    @State private var search: TaskSearchModel
    @State private var isEditingStatuses = false
    /// The Task whose detail view is open.
    @State private var openTask: TaskSelection?
    @State private var isGoingToKey = false
    @State private var keyToFind = ""
    @FocusState private var isNewTaskFieldFocused: Bool
    @Environment(AppNavigator.self) private var navigator: AppNavigator?
    private let commands: CommandLayer

    init(commands: CommandLayer) {
        _model = State(initialValue: TrackerBoardModel(commands: commands))
        _search = State(initialValue: TaskSearchModel(commands: commands))
        self.commands = commands
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            newTaskField
            if search.isSearching {
                TaskSearchResultsView(model: search) { openTask = TaskSelection(id: $0) }
            } else {
                boardColumns
            }
        }
        .padding()
        .navigationTitle("Tracker")
        .searchable(text: $search.text, prompt: "Search Tasks or keys")
        .task(id: search.text) { await search.search() }
        .task { await search.followUpdates() }
        .toolbar {
            ToolbarItem {
                Picker("Show", selection: $model.filter) {
                    Text("All Tasks").tag(BoardFilter.allTasks)
                    Text("Untriaged").tag(BoardFilter.untriaged)
                    if !model.projects.isEmpty {
                        Divider()
                        ForEach(model.projects) { project in
                            Text("\(project.name) (\(project.key))").tag(BoardFilter.project(id: project.id))
                        }
                    }
                }
                .pickerStyle(.menu)
            }
            ToolbarItem {
                Button {
                    goToKey()
                } label: {
                    Label("Go to Key", systemImage: "number")
                }
                .screenShortcutOutsideTheMac(.goToTaskKey)
                .help("Open a Task by its Task key or an earlier key")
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
            StatusEditorView(commands: commands)
        }
        .alert("Go to Key", isPresented: $isGoingToKey) {
            TextField("Task key, e.g. ORG-12", text: $keyToFind)
                #if os(iOS)
                .textInputAutocapitalization(.characters)
                #endif
                .autocorrectionDisabled()
            Button("Open") {
                let key = keyToFind
                _Concurrency.Task {
                    if let id = await model.findTask(key: key) { openTask = TaskSelection(id: id) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("A Task's current key or any key it had before it moved.")
        }
        .sheet(item: $openTask) { selection in
            TaskDetailView(commands: commands, taskID: selection.id)
        }
        .task {
            await model.refresh()
            await model.followUpdates()
        }
        .onAreaRequest(navigator) { navigator in
            if navigator.take(.newTask) {
                openTask = nil
                isNewTaskFieldFocused = true
            } else if navigator.take(.goToTaskKey) {
                openTask = nil
                goToKey()
            }
        }
    }

    private func goToKey() {
        keyToFind = ""
        isGoingToKey = true
    }

    private var boardColumns: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 12) {
                if let board = model.board {
                    ForEach(board.columns) { column in
                        StatusColumnView(
                            column: column,
                            board: board,
                            projects: model.projects,
                            move: { taskID, statusID in
                                _Concurrency.Task { await model.move(taskID, to: statusID) }
                            },
                            open: { task in openTask = TaskSelection(id: task.id) },
                            delete: { task in _Concurrency.Task { await model.delete(task.id) } }
                        )
                    }
                }
            }
            .padding(.bottom)
        }
    }

    private var newTaskField: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                TextField(model.newTaskProjectKey.map { "New Task in \($0)" } ?? "New Task", text: $model.newTaskTitle)
                    .textFieldStyle(.roundedBorder)
                    .focused($isNewTaskFieldFocused)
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
    let board: Board
    let projects: [Project]
    let move: (OrganaiserCore.Task.ID, Status.ID) -> Void
    let open: (OrganaiserCore.Task) -> Void
    let delete: (OrganaiserCore.Task) -> Void

    @State private var isTargeted = false

    /// All Statuses in board order, for the cards' "Move to" menu.
    private var statuses: [Status] { board.columns.map(\.status) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(column.status.name).font(.headline)
                Spacer()
                Text("\(column.tasks.count)").foregroundStyle(.secondary)
            }
            ForEach(column.tasks) { task in
                TaskCard(cardContent(for: task))
                    .onTapGesture { open(task) }
                    .draggable(task.id.uuidString)
                    .contextMenu {
                        Button("Open") { open(task) }
                        moveMenu(for: task)
                        Divider()
                        Button("Delete", role: .destructive) { delete(task) }
                    }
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
            in: RoundedRectangle(cornerRadius: Radius.large)
        )
        .dropDestination(for: String.self) { items, _ in
            let taskIDs = items.compactMap(UUID.init(uuidString:))
            for taskID in taskIDs { move(taskID, column.status.id) }
            return !taskIDs.isEmpty
        } isTargeted: { isTargeted = $0 }
    }

    private func cardContent(for task: OrganaiserCore.Task) -> TaskCardContent {
        TaskCardContent(
            task: task,
            status: column.status,
            project: task.projectID.flatMap { id in projects.first { $0.id == id } },
            on: RelativeDays(today: board.today, timeZone: .current, locale: .current)
        )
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

/// Identifies the Task whose detail view is open.
private struct TaskSelection: Identifiable {
    let id: UUID
}
