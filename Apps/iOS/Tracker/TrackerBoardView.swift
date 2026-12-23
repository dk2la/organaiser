import Foundation
import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Tracker board of the iPhone: a field to create a Task and one column per Status of the shown Project (or
/// of the untriaged Tasks), or per Status category for all Tasks, with a way to the Projects. Its search field
/// finds any Task (including old completed ones) and shows the results instead of the columns.
struct TrackerBoardView: View {
    @State private var model: TrackerBoardModel
    @State private var search: TaskSearchModel
    @State private var isShowingStatuses = false
    /// The Task whose detail view is open.
    @State private var openTask: TaskSelection?
    @State private var isGoingToKey = false
    @State private var keyToFind = ""
    @FocusState private var isNewTaskFieldFocused: Bool
    private let commands: CommandLayer

    init(commands: CommandLayer) {
        _model = State(initialValue: TrackerBoardModel(commands: commands))
        _search = State(initialValue: TaskSearchModel(commands: commands))
        self.commands = commands
    }

    var body: some View {
        Group {
            if search.isSearching {
                TaskSearchResultsView(model: search) { openTask = TaskSelection(id: $0) }
            } else {
                board
            }
        }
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
                .keyboardShortcut(.commandPalette)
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
                Button("Statuses", systemImage: "list.bullet") { isShowingStatuses = true }
            }
        }
        .sheet(isPresented: $isShowingStatuses) {
            _Concurrency.Task { await model.refresh() }
        } content: {
            StatusEditorView(commands: commands, projectID: model.shownProjectID)
        }
        .alert("Go to Key", isPresented: $isGoingToKey) {
            TextField("Task key, e.g. ORG-12", text: $keyToFind)
                .textInputAutocapitalization(.characters)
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
        .navigationDestination(item: $openTask) { open in
            TaskDetailView(commands: commands, taskID: open.id, presentation: .pushed)
        }
        .task {
            await model.refresh()
            await model.followUpdates()
        }
    }

    private func goToKey() {
        keyToFind = ""
        isGoingToKey = true
    }

    @ViewBuilder private var board: some View {
        if let board = model.board {
            PhoneBoard(board: board, actions: boardActions, newTaskField: newTaskField)
        } else {
            ColorRole.surface.color
                .overlay { ProgressView() }
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private var boardActions: BoardActions {
        BoardActions(
            projects: model.projects,
            move: { taskID, statusID in _Concurrency.Task { await model.move(taskID, to: statusID) } },
            open: { task in openTask = TaskSelection(id: task.id) },
            delete: { task in _Concurrency.Task { await model.delete(task.id) } }
        )
    }

    private var newTaskField: NewTaskField {
        NewTaskField(model: model, isFocused: $isNewTaskFieldFocused)
    }
}

/// Identifies the Task whose detail is open.
struct TaskSelection: Identifiable, Hashable {
    let id: UUID
}
