import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// A stored Note on a screen of its own, opened from a Task.
struct NoteView: View {
    @State private var page: NotePageModel
    private let close: () -> Void

    init(commands: CommandLayer, noteID: Note.ID, close: @escaping () -> Void) {
        self.close = close
        _page = State(initialValue: NotePageModel(commands: commands, noteID: noteID))
    }

    var body: some View {
        NotePageView(page: page) {
            _Concurrency.Task { if await page.delete() { close() } }
        }
        #if os(macOS)
        .screenBar("Note")
        #endif
    }
}

/// An open Note: a page to write in, with its Project above the text, and the Tasks generated from it and the
/// Proposals for more below. It saves itself (see `NotePageModel`).
struct NotePageView: View {
    let page: NotePageModel
    /// Escape was pressed in the text.
    var onEscape: () -> Void = {}
    let delete: () -> Void
    @State private var tasksModel: NoteTasksModel
    @State private var openedTask: OpenedTask?

    init(page: NotePageModel, onEscape: @escaping () -> Void = {}, delete: @escaping () -> Void) {
        self.page = page
        self.onEscape = onEscape
        self.delete = delete
        _tasksModel = State(initialValue: NoteTasksModel(
            service: AppDependencies.makeCaptureService(commands: page.commands), noteID: page.noteID))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.large) {
                NoteProperties(page: page, isGenerating: tasksModel.isGenerating, generate: generate, delete: delete)
                messages
                if page.isLoaded { editor }
                if !page.tasks.isEmpty {
                    NoteTasksList(tasks: page.tasks) { openedTask = OpenedTask(id: $0.id) }
                }
                NoteTaskProposals(model: tasksModel)
            }
            .frame(maxWidth: NoteStyle.textWidth, alignment: .leading)
            .padding(.horizontal, Self.style.horizontalPadding)
            .padding(.vertical, Spacing.xxLarge)
            .frame(maxWidth: .infinity)
        }
        .background {
            // Beside and below the text.
            ColorRole.background.color
                .onTapGesture { page.putCursorInText() }
                .accessibilityHidden(true)
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .opensTask($openedTask, commands: page.commands)
        .savesTypedTexts(of: page)
        #if os(macOS)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            _Concurrency.Task { await page.saveChangedTexts() }
        }
        #endif
        .task {
            if !page.isNew { await tasksModel.load() }
            await page.follow()
        }
    }

    private var editor: some View {
        NoteTextEditor(text: page.text, wantsCursor: page.wantsCursor, actions: NoteTextEditor.Actions(
            type: { page.type($0) },
            begin: { page.beginWriting() },
            end: { _Concurrency.Task { await page.endWriting() } },
            escape: { onEscape() },
            cursorIsPlaced: { page.cursorIsPlaced() }))
    }

    @ViewBuilder private var messages: some View {
        if let message = page.errorMessage {
            Text(message)
                .font(TextRole.callout.font)
                .foregroundStyle(ColorRole.danger.color)
        }
        if page.isGone {
            Text("This Note was deleted. Writing on brings it back.")
                .font(TextRole.callout.font)
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
        }
        if page.changedElsewhere {
            HStack(spacing: Spacing.small) {
                Text("Changed elsewhere while you were writing.")
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
                Button("Use That Version") { page.takeOtherVersion() }
                    .buttonStyle(.borderless)
            }
            .font(TextRole.callout.font)
        }
    }

    /// From what is written by now.
    private func generate() {
        _Concurrency.Task {
            await page.saveChangedTexts()
            await tasksModel.generate()
        }
    }

    private static let style = NoteStyle.for(.current)
}

/// The line above the text (prototype `.props`): the Project, Generate Tasks and Trash.
private struct NoteProperties: View {
    let page: NotePageModel
    let isGenerating: Bool
    let generate: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: Spacing.xLarge) {
            Menu {
                Picker("Project", selection: Binding(get: { page.project?.key }, set: { key in
                    _Concurrency.Task { await page.setProject(key: key) }
                })) {
                    Text("No Project").tag(String?.none)
                    ForEach(page.projects) { project in
                        Text("\(project.name) (\(project.key))").tag(Optional(project.key))
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Label(page.project?.name ?? "Add to Project", systemImage: "folder")
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Project")
            Button("Generate Tasks", systemImage: "sparkles", action: generate)
                .help("Propose Tasks from this Note")
                .disabled(page.isEmpty || isGenerating)
            Button("Move to Trash", systemImage: "trash", action: delete)
                .labelStyle(.iconOnly)
                .help("Move to Trash")
        }
        .buttonStyle(.plain)
        .menuStyle(.button)
        .font(TextRole.callout.font)
        .foregroundStyle(ColorRole.trackerTextSecondary.color)
        .lineLimit(1)
    }
}

/// The Tasks generated from the Note (prototype "Tasks from this Note"): Task key and title; each opens
/// its detail.
private struct NoteTasksList: View {
    let tasks: [OrganaiserCore.Task]
    let open: (OrganaiserCore.Task) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            SectionHeader("Tasks from this Note")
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
