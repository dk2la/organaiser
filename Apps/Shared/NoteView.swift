import OrganaiserCore
import SwiftUI

/// One Note: its Markdown rendered with the Tasks generated from it, or a form to edit its title,
/// Project and text. "Generate Tasks" turns the Note into Task Proposals to confirm or discard.
struct NoteView: View {
    @State private var model: NoteModel
    @State private var tasksModel: NoteTasksModel
    @State private var openedTask: OpenedTask?
    @Environment(\.dismiss) private var dismiss
    private let commands: CommandLayer

    init(commands: CommandLayer, noteID: Note.ID) {
        self.commands = commands
        _model = State(initialValue: NoteModel(commands: commands, noteID: noteID))
        _tasksModel = State(initialValue: NoteTasksModel(
            service: AppDependencies.makeCaptureService(commands: commands), noteID: noteID))
    }

    var body: some View {
        Group {
            if model.isEditing {
                editor
            } else {
                reader
            }
        }
        .navigationTitle(model.isEditing ? "Edit Note" : model.details?.note.title ?? "Note")
        .toolbar {
            if model.isEditing {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { model.cancelEditing() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppAction.saveNote.title) { _Concurrency.Task { await model.save() } }
                        .keyboardShortcut(.saveNote)
                }
            } else {
                ToolbarItem {
                    Button("Generate Tasks", systemImage: "sparkles") {
                        _Concurrency.Task { await tasksModel.generate() }
                    }
                    .help("Propose Tasks from this Note")
                    .disabled(model.details == nil || tasksModel.isGenerating)
                }
                ToolbarItem {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        _Concurrency.Task {
                            if await model.delete() { dismiss() }
                        }
                    }
                    .disabled(model.details == nil)
                }
                ToolbarItem {
                    Button(AppAction.editNote.title) { model.startEditing() }
                        .keyboardShortcut(.editNote)
                        .disabled(model.details == nil)
                }
            }
        }
        .sheet(item: $openedTask) { opened in
            TaskDetailView(commands: commands, taskID: opened.id)
        }
        .task {
            await tasksModel.load()
            await model.refresh()
            await model.followUpdates()
        }
    }

    private var reader: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                errorText
                if let details = model.details {
                    if let project = details.project {
                        Label("\(project.name) (\(project.key))", systemImage: "folder")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    if details.note.body.isEmpty {
                        Text("This Note is empty. Choose Edit to write in Markdown.")
                            .foregroundStyle(.secondary)
                    } else {
                        MarkdownView(markdown: details.note.body)
                    }
                    NoteTasksList(tasks: details.tasks) { openedTask = OpenedTask(id: $0.id) }
                }
                NoteTaskProposals(model: tasksModel)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
    }

    private var editor: some View {
        Form {
            errorText
            TextField("Title", text: $model.title)
            Picker("Project", selection: $model.projectKey) {
                Text("No Project").tag(String?.none)
                ForEach(model.projects) { project in
                    Text("\(project.name) (\(project.key))").tag(Optional(project.key))
                }
            }
            Section("Text (Markdown)") {
                TextEditor(text: $model.text)
                    .font(.body.monospaced())
                    .frame(minHeight: 240)
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var errorText: some View {
        if let message = model.errorMessage {
            Text(message)
                .font(.callout)
                .foregroundStyle(.red)
        }
    }
}

/// The Tasks generated from the Note; each opens its detail.
private struct NoteTasksList: View {
    let tasks: [OrganaiserCore.Task]
    let open: (OrganaiserCore.Task) -> Void

    var body: some View {
        if !tasks.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Divider()
                Text("Tasks").font(.headline)
                ForEach(tasks) { task in
                    Button { open(task) } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(task.key.description)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                            Text(task.title)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Open Task \(task.key.description)")
                }
            }
        }
    }
}

/// The latest Task Proposals generated from the Note, with Confirm / Discard on each card.
private struct NoteTaskProposals: View {
    let model: NoteTasksModel
    @State private var editing: Proposal?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.isGenerating {
                Divider()
                ProgressView("Generating Tasks…")
            }
            if let message = model.errorMessage {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.red)
            }
            if model.canRetry {
                Button("Retry") { _Concurrency.Task { await model.retry() } }
            }
            // Shown while something is left to decide; confirmed Tasks appear in the Note's Task list.
            if let batch = model.batch, batch.status == .processed,
               batch.proposals.isEmpty || batch.proposals.contains(where: { $0.state == .pending }) {
                Divider()
                Text("Proposed Tasks").font(.headline)
                if batch.proposals.isEmpty {
                    Text("The Note has nothing to turn into Tasks.").foregroundStyle(.secondary)
                }
                ForEach(batch.proposals) { proposal in
                    ProposalCard(
                        proposal: proposal,
                        isBusy: model.busyProposals.contains(proposal.id),
                        confirm: { _Concurrency.Task { await model.confirm(proposal) } },
                        edit: { editing = proposal },
                        discard: { _Concurrency.Task { await model.discard(proposal) } }
                    )
                }
                if !batch.rejectedCalls.isEmpty {
                    RejectedCallsView(calls: batch.rejectedCalls)
                }
            }
        }
        .sheet(item: $editing) { proposal in
            ProposalEditor(proposal: proposal, model: model, allowsTypeChange: false)
        }
    }
}
