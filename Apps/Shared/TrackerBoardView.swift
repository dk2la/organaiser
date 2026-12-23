import Foundation
import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Tracker board: a field to create a Task and one column per Status of the shown Project (or of the
/// untriaged Tasks), or per Status category for all Tasks, with a way to the Projects. Its search field finds any
/// Task (including old completed ones) and shows the results instead of the columns.
struct TrackerBoardView: View {
    @State private var model: TrackerBoardModel
    @State private var search: TaskSearchModel
    @State private var isShowingStatuses = false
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
                #if os(macOS)
                Button("Edit Statuses", systemImage: "slider.horizontal.3") { isShowingStatuses = true }
                #else
                Button("Statuses", systemImage: "list.bullet") { isShowingStatuses = true }
                #endif
            }
        }
        .sheet(isPresented: $isShowingStatuses) {
            _Concurrency.Task { await model.refresh() }
        } content: {
            StatusEditorView(commands: commands, projectID: model.shownProjectID)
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
        .taskDetail($openTask, commands: commands)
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

    @ViewBuilder private var board: some View {
        if let board = model.board {
            #if os(macOS)
            MacBoard(board: board, actions: boardActions, newTaskField: newTaskField)
            #else
            PhoneBoard(board: board, actions: boardActions, newTaskField: newTaskField)
            #endif
        } else {
            ColorRole.surface.color
                .overlay { ProgressView() }
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private var boardActions: BoardActions {
        BoardActions(
            projects: model.projects,
            selectedTaskID: openTask?.id,
            move: { taskID, statusID in _Concurrency.Task { await model.move(taskID, to: statusID) } },
            drop: { taskID, column in _Concurrency.Task { await model.move(taskID, to: column) } },
            open: { task in openTask = TaskSelection(id: task.id) },
            delete: { task in _Concurrency.Task { await model.delete(task.id) } }
        )
    }

    private var newTaskField: NewTaskField {
        NewTaskField(model: model, isFocused: $isNewTaskFieldFocused)
    }
}

/// Identifies the Task whose detail is open; on the Mac board its card is the selected one.
struct TaskSelection: Identifiable, Hashable {
    let id: UUID
}

private extension View {
    /// Shows the open Task: in the inspector pane next to the board on the Mac (as the prototype's detail
    /// pane), pushed onto the navigation stack on the iPhone.
    @ViewBuilder
    func taskDetail(_ selection: Binding<TaskSelection?>, commands: CommandLayer) -> some View {
        #if os(macOS)
        inspector(isPresented: Binding(
            get: { selection.wrappedValue != nil },
            set: { if !$0 { selection.wrappedValue = nil } }
        )) {
            if let open = selection.wrappedValue {
                TaskDetailView(commands: commands, taskID: open.id, presentation: .inspector {
                    selection.wrappedValue = nil
                })
                .id(open.id)
                .inspectorColumnWidth(min: 300, ideal: 350, max: 480)
            }
        }
        #else
        navigationDestination(item: selection) { open in
            TaskDetailView(commands: commands, taskID: open.id, presentation: .pushed)
        }
        #endif
    }
}
