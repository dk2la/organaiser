#if os(macOS)
import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// A Task as a full page of the Mac Tracker: title, description and Checklist items on the left, the set
/// properties on the right (below the title in a narrow window). Everything is edited in place: a text is
/// saved when its field is left, the rest at once (see `TaskPageModel`).
/// Below the text come the subtasks and the timeline, beside it the Relations; each shows only when there is something
/// in it.
struct TaskPageView: View {
    enum Presentation {
        /// The whole screen; `back` returns to where the Task was opened from.
        case page(back: () -> Void)
        /// A card over the list.
        case peek(close: () -> Void, open: () -> Void)
    }

    @State private var model: TaskPageModel
    @State private var width: CGFloat = 1000
    @FocusState private var focus: TaskPageField?
    private let commands: CommandLayer
    private let presentation: Presentation
    /// Takes the actions of the keyboard to this page while it is shown.
    @Environment(TaskActionsModel.self) private var actions: TaskActionsModel?
    @Environment(AppNavigator.self) private var navigator: AppNavigator?
    /// Opens the Note the Task came from; nil shows it without a link.
    private let openNote: ((Note.ID) -> Void)?

    init(
        commands: CommandLayer, taskID: OrganaiserCore.Task.ID, presentation: Presentation,
        commentDrafts: any CommentDraftStore, openNote: ((Note.ID) -> Void)? = nil
    ) {
        self.commands = commands
        self.presentation = presentation
        self.openNote = openNote
        _model = State(initialValue: TaskPageModel(
            commands: commands, taskID: taskID, commentDrafts: commentDrafts))
    }

    private var showsSidebar: Bool { TaskPageMetrics.showsSidebar(width: width) }

    var body: some View {
        VStack(spacing: 0) {
            TaskPageHeader(model: model, presentation: presentation)
            switch model.state {
            case .loading: Color.clear
            case .shown: page
            case .inTrash: TaskPageInTrash(model: model)
            case .gone: EmptyMessage("This Task no longer exists.")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ColorRole.background.color)
        .onAppear { actions?.page = model }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(of: focus) { old, _ in _Concurrency.Task { await model.save(leaving: old) } }
        .onDisappear {
            if actions?.page === model { actions?.page = nil }
        }
        .savesTypedTexts(of: model)
        .task { await model.follow() }
        .sheet(isPresented: $model.isScheduling) {
            ScheduleTaskView(
                title: model.details?.task.title ?? "", calendars: model.calendars, message: model.calendarMessage
            ) {
                await model.schedule(calendarID: $0, start: $1, end: $2)
            }
        }
    }

    private var page: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    errorMessage
                    if let parent = model.parent {
                        TaskPageParent(parent: parent, model: model, open: open)
                            .padding(.bottom, Spacing.xSmall)
                    }
                    TaskPageTitle(model: model, focus: $focus)
                    if !showsSidebar {
                        properties(.belowTitle).padding(.top, Spacing.large)
                        if !model.relations.isEmpty {
                            TaskPageRelations(model: model, open: open)
                                .padding(.leading, -Spacing.medium)
                                .padding(.top, Spacing.large)
                        }
                    }
                    TaskPageDescription(model: model, focus: $focus)
                        .padding(.top, Spacing.xLarge)
                    TaskPageChecklist(model: model, focus: $focus)
                        .padding(.top, TaskPageMetrics.sectionSpacing)
                    if model.showsSubtasks {
                        TaskPageSubtasks(model: model, open: open)
                            .padding(.top, TaskPageMetrics.sectionSpacing)
                    }
                    if let issue = model.details?.issue {
                        TaskPageIssue(issue: issue)
                            .padding(.top, TaskPageMetrics.sectionSpacing)
                    }
                    if !model.pullRequests.isEmpty {
                        TaskPagePullRequests(links: model.pullRequests, remove: model.removePullRequest)
                            .padding(.top, TaskPageMetrics.sectionSpacing)
                    }
                    TaskPageTimeline(model: model)
                        .padding(.top, TaskPageMetrics.sectionSpacing)
                }
                .frame(maxWidth: TaskPageMetrics.textWidth, alignment: .leading)
                .padding(.horizontal, showsSidebar ? TaskPageMetrics.textInset : TaskPageMetrics.narrowTextInset)
                .padding(.vertical, TaskPageMetrics.sectionSpacing)
                .frame(maxWidth: .infinity)
            }
            if showsSidebar {
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.xLarge) {
                        properties(.sidebar)
                        TaskPageRelations(model: model, open: open)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Spacing.medium)
                    .padding(.vertical, Spacing.xLarge)
                }
                .frame(width: TaskPageMetrics.sidebarWidth)
            }
        }
    }

    private func open(_ task: OrganaiserCore.Task.ID) { navigator?.open(task: task) }

    private func properties(_ placement: TaskPageProperties.Placement) -> some View {
        TaskPageProperties(model: model, commands: commands, placement: placement, openNote: openNote)
    }

    @ViewBuilder private var errorMessage: some View {
        if let message = model.errorMessage {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(ColorRole.danger.color)
                Button("Dismiss", systemImage: "xmark") { model.errorMessage = nil }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
            .font(TextRole.callout.font)
            .padding(.bottom, Spacing.large)
        }
    }
}

/// The bar on top: where the Task is and what can be done with it as a whole. On a page it is the bar every screen has,
/// over the list one with less in it.
private struct TaskPageHeader: View {
    let model: TaskPageModel
    let presentation: TaskPageView.Presentation

    private var key: String { model.details?.task.key.description ?? "" }
    private var project: String { model.project?.name ?? "" }

    var body: some View {
        switch presentation {
        case .page: ScreenBar(title: key, subtitle: project, tools: tools)
        case .peek(let close, let open): peekBar(close: close, open: open)
        }
    }

    private func peekBar(close: @escaping () -> Void, open: @escaping () -> Void) -> some View {
        HStack(spacing: Spacing.small) {
            button("Close", icon: "xmark", keys: .clearSelection, action: close)
            Text(key)
                .fontWeight(.semibold)
                .foregroundStyle(ColorRole.text.color)
                .textSelection(.enabled)
                .layoutPriority(1)
            Text(project).foregroundStyle(ColorRole.textSecondary.color)
            Spacer(minLength: Spacing.medium)
            tools
            button(AppAction.openTask.title, icon: "arrow.up.left.and.arrow.down.right", keys: .openTask, action: open)
        }
        .font(TextRole.callout.font)
        .lineLimit(1)
        .padding(.horizontal, Spacing.medium)
        .frame(height: TaskPageMetrics.headerHeight)
        .edgeLine(.bottom)
    }

    @ViewBuilder private var tools: some View {
        if model.isBlocked { TaskPageBlockedMark() }
        if model.state == .shown { menu }
    }

    private func button(
        _ title: String, icon: String, keys: AppAction, action: @escaping () -> Void
    ) -> some View {
        let help = ([title] + keys.readableKeys.prefix(1).map { "(\($0))" }).joined(separator: " ")
        return IconButton(title, systemImage: icon, help: help, action: action)
    }

    /// Leaves the page of a Task that was moved to Trash; the peek goes on to the next Task by itself.
    private func leave() {
        if case .page(let back) = presentation { back() }
    }

    private var menu: some View {
        ActionsMenu("More") {
            Button("Copy Task Key") { Clipboard.copy(key) }
            Button(AppAction.copyBranchName.title) {
                guard let task = model.details?.task else { return }
                Clipboard.copy(task.branchName)
                _Concurrency.Task { await model.branchNameWasCopied() }
            }
            Divider()
            Button(AppAction.moveToTrash.title, role: .destructive) {
                _Concurrency.Task {
                    if await model.moveToTrash() { leave() }
                }
            }
            if let keys = model.earlierKeys {
                Divider()
                Text("Earlier keys that still work: \(keys)")
            }
        }
    }
}
#endif
