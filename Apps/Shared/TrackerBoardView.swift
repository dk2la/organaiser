import OrganaiserCore
import SwiftUI

/// The Tracker board: a field to create a Task and one column per Status.
struct TrackerBoardView: View {
    @State private var model: TrackerBoardModel

    init(commands: CommandLayer) {
        _model = State(initialValue: TrackerBoardModel(commands: commands))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            newTaskField
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(model.board?.columns ?? []) { column in
                        StatusColumnView(column: column)
                    }
                }
                .padding(.bottom)
            }
        }
        .padding()
        .navigationTitle("Tracker")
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

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(column.status.name).font(.headline)
                Spacer()
                Text("\(column.tasks.count)").foregroundStyle(.secondary)
            }
            ForEach(column.tasks) { task in
                TaskCardView(task: task)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: 240, alignment: .topLeading)
        .frame(minHeight: 200, alignment: .top)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// A Task on the board: its Task key and title.
private struct TaskCardView: View {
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
