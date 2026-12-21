import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// One Note: its Markdown rendered with the Tasks generated from it, or a form to edit its title,
/// Project and text. "Generate Tasks" turns the Note into Task Proposals to confirm or discard.
struct NoteView: View {
    @State private var model: NoteModel
    @State private var tasksModel: NoteTasksModel
    @State private var openedTask: OpenedTask?
    @Environment(\.dismiss) private var dismiss
    private let commands: CommandLayer
    /// Called after the Note moves to Trash when it is shown beside a list (Mac); nil dismisses the screen.
    private let onDeleted: (() -> Void)?

    init(commands: CommandLayer, noteID: Note.ID, onDeleted: (() -> Void)? = nil) {
        self.commands = commands
        self.onDeleted = onDeleted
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
                            if await model.delete() {
                                if let onDeleted { onDeleted() } else { dismiss() }
                            }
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

    /// The Note on its paper (prototype `.ned` / iPhone note screen): title, Project, Markdown, its Tasks and
    /// the Proposals generated from it.
    private var reader: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.medium) {
                errorText
                if let details = model.details {
                    Text(details.note.title)
                        .font(Self.titleFont)
                        .foregroundStyle(ColorRole.text.color)
                        .textSelection(.enabled)
                    if let project = details.project {
                        Pill(project.name, style: .neutral)
                            .help("Project \(project.key)")
                    }
                    if details.note.body.isEmpty {
                        Text("This Note is empty. Choose Edit to write in Markdown.")
                            .foregroundStyle(ColorRole.textSecondary.color)
                    } else {
                        MarkdownView(markdown: details.note.body)
                    }
                    NoteTasksList(tasks: details.tasks) { openedTask = OpenedTask(id: $0.id) }
                        .padding(.top, Spacing.medium)
                }
                NoteTaskProposals(model: tasksModel)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Self.horizontalPadding)
            .padding(.vertical, Spacing.large)
        }
        .background(ColorRole.notePaper.color)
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
                    .font(TextRole.code.font)
                    .lineSpacing(MarkdownStyle.lineSpacing)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 240)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(ColorRole.notePaper.color)
    }

    @ViewBuilder private var errorText: some View {
        if let message = model.errorMessage {
            Text(message)
                .font(TextRole.callout.font)
                .foregroundStyle(ColorRole.danger.color)
        }
    }

    /// The prototype's 22 pt bold Note title.
    private static let titleFont: Font = {
        #if os(macOS)
        TextRole.title.font.bold()
        #else
        TextRole.title2.font.bold()
        #endif
    }()

    /// The prototype's paper margin: 26 pt on the Mac, 16 pt on the iPhone.
    private static let horizontalPadding: CGFloat = {
        #if os(macOS)
        Spacing.xxLarge
        #else
        Spacing.xLarge
        #endif
    }()
}

/// The Tasks generated from the Note (prototype "Tasks from this Note"): Task key and title; each opens
/// its detail.
private struct NoteTasksList: View {
    let tasks: [OrganaiserCore.Task]
    let open: (OrganaiserCore.Task) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            SectionHeader("Tasks from this Note")
            if tasks.isEmpty {
                Text("None yet. “Generate Tasks” turns list lines into Proposals.")
                    .foregroundStyle(ColorRole.textSecondary.color)
            }
            ForEach(tasks) { task in
                Button { open(task) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                        TaskKeyLabel(task.key.description)
                        Text(task.title)
                            .foregroundStyle(.tint)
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

/// The latest Task Proposals generated from the Note, on the shared Proposal cards. An error from a card's
/// action shows on that card; any other error shows above the cards.
private struct NoteTaskProposals: View {
    let model: NoteTasksModel
    @State private var editing: Proposal?
    /// The card the user last acted on and the error that action left, if any.
    @State private var failure: (proposal: Proposal.ID, message: String)?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            if model.isGenerating {
                ProgressView("Generating Tasks…")
                    .padding(.top, Spacing.medium)
            }
            if let message = model.errorMessage, failure?.message != message {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(TextRole.callout.font)
                    .foregroundStyle(ColorRole.danger.color)
            }
            if model.canRetry {
                Button("Retry") { _Concurrency.Task { await model.retry() } }
            }
            // Shown while something is left to decide; confirmed Tasks appear in the Note's Task list.
            if let batch = model.batch, batch.status == .processed,
               batch.proposals.isEmpty || batch.proposals.contains(where: { $0.state == .pending }) {
                SectionHeader("Proposed Tasks")
                    .padding(.top, Spacing.medium)
                if batch.proposals.isEmpty {
                    Text("The Note has nothing to turn into Tasks.")
                        .foregroundStyle(ColorRole.textSecondary.color)
                }
                ForEach(batch.proposals) { proposal in
                    ProposalCard(
                        proposal: proposal,
                        isBusy: model.busyProposals.contains(proposal.id),
                        errorMessage: failure?.proposal == proposal.id ? failure?.message : nil,
                        confirm: { act(on: proposal) { await model.confirm(proposal) } },
                        edit: { editing = proposal },
                        discard: { act(on: proposal) { await model.discard(proposal) } }
                    )
                }
                if !batch.rejectedCalls.isEmpty {
                    RejectedCallsView(calls: batch.rejectedCalls)
                }
            }
        }
        .sheet(item: $editing) { proposal in
            ProposalEditor(
                proposal: proposal,
                model: NoteProposalEditRecorder(model: model) { id, message in failure = message.map { (id, $0) } },
                allowsTypeChange: false
            )
        }
        .onChange(of: model.isGenerating) { failure = nil }
    }

    /// Runs a card's action and keeps its error on the card.
    private func act(on proposal: Proposal, _ action: @escaping () async -> Void) {
        _Concurrency.Task {
            await action()
            failure = model.errorMessage.map { (proposal.id, $0) }
        }
    }
}

/// Passes the editor's save through to the model and reports whether it failed, so the error shows on
/// the edited Proposal's card.
@MainActor
private final class NoteProposalEditRecorder: ProposalEditing {
    let model: NoteTasksModel
    let report: (Proposal.ID, String?) -> Void

    init(model: NoteTasksModel, report: @escaping (Proposal.ID, String?) -> Void) {
        self.model = model
        self.report = report
    }

    func edit(_ proposal: Proposal, to command: ProposedCommand) async {
        await model.edit(proposal, to: command)
        report(proposal.id, model.errorMessage)
    }

    func editingChoices() async -> ProposalEditingChoices {
        await model.editingChoices()
    }
}
