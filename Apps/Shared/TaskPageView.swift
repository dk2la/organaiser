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
            Divider()
            switch model.state {
            case .loading: Color.clear
            case .shown: page
            case .inTrash: inTrash
            case .gone: ContentUnavailableView("This Task no longer exists", systemImage: "questionmark.square.dashed")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ColorRole.background.color)
        .modifier(PageTitle(presentation: presentation, title: model.details?.task.key.description ?? "Task"))
        .onAppear { actions?.page = model }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(of: focus) { old, _ in save(old) }
        .onDisappear {
            if actions?.page === model { actions?.page = nil }
            _Concurrency.Task { await model.saveTexts() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            saveBeforeQuitting()
        }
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

    private var inTrash: some View {
        ContentUnavailableView {
            Label("This Task is in Trash", systemImage: "trash")
        } description: {
            if let message = model.errorMessage { Text(message) }
        } actions: {
            Button("Restore") { _Concurrency.Task { await model.restore() } }
        }
    }

    /// Saves the field the user has just left.
    private func save(_ field: TaskPageField?) {
        _Concurrency.Task {
            switch field {
            case .title: await model.saveTitle()
            case .description: await model.saveDescription()
            case .item(let item): await model.saveItem(item)
            case .newItem: await model.addItem()
            case nil: break
            }
        }
    }

    /// The app quits without closing its pages, so what was typed last is saved here. Waiting does not block the
    /// command layer, which never needs the main thread; the limit is for a disk that does not answer.
    private func saveBeforeQuitting() {
        let unsaved = model.unsavedCommands
        guard !unsaved.isEmpty else { return }
        let saved = DispatchSemaphore(value: 0)
        _Concurrency.Task.detached { [commands] in
            for command in unsaved { _ = try? await commands.execute(command, as: .user) }
            saved.signal()
        }
        _ = saved.wait(timeout: .now() + 2)
    }
}

/// Names the window after the Task; a peek leaves it to the list.
private struct PageTitle: ViewModifier {
    let presentation: TaskPageView.Presentation
    let title: String

    func body(content: Content) -> some View {
        if case .page = presentation { content.navigationTitle(title) } else { content }
    }
}

/// The fields of the page that can have the keyboard focus.
enum TaskPageField: Hashable {
    case title
    case description
    case item(ChecklistItem.ID)
    case newItem
}

/// The bar on top: the way back, where the Task is, and what can be done with it as a whole.
private struct TaskPageHeader: View {
    let model: TaskPageModel
    let presentation: TaskPageView.Presentation

    var body: some View {
        HStack(spacing: Spacing.xSmall) {
            switch presentation {
            case .page(let back): button("Back", icon: "chevron.left", keys: .clearSelection, action: back)
            case .peek(let close, _): button("Close", icon: "xmark", keys: .clearSelection, action: close)
            }
            if let project = model.project {
                Text(project.name)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
                Image(systemName: "chevron.right")
                    .imageScale(.small)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
                    .accessibilityHidden(true)
            }
            if let key = model.details?.task.key.description {
                Text(key)
                    .monospacedDigit()
                    .foregroundStyle(ColorRole.text.color)
                    .textSelection(.enabled)
                    .help(model.earlierKeys.map { "Earlier keys that still work: \($0)" } ?? "Task key")
                    .layoutPriority(1)
            }
            if model.isBlocked { TaskPageBlockedMark().padding(.leading, Spacing.medium) }
            Spacer(minLength: Spacing.medium)
            if case .peek(_, let open) = presentation {
                button(
                    AppAction.openTask.title, icon: "arrow.up.left.and.arrow.down.right", keys: .openTask, action: open)
            }
            if model.state == .shown { menu }
        }
        .font(TrackerMetrics.current.keyFont.font)
        .lineLimit(1)
        .padding(.horizontal, Spacing.medium)
        .frame(height: TaskPageMetrics.headerHeight)
    }

    private func button(
        _ title: String, icon: String, keys: AppAction, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) { TaskPropertyIconView(.symbol(icon)) }
            .buttonStyle(TrackerButtonStyle())
            .accessibilityLabel(title)
            .help(([title] + keys.readableKeys.prefix(1).map { "(\($0))" }).joined(separator: " "))
    }

    /// Leaves the page of a Task that was moved to Trash; the peek goes on to the next Task by itself.
    private func leave() {
        if case .page(let back) = presentation { back() }
    }

    private var menu: some View {
        Menu("More", systemImage: "ellipsis") {
            Button("Copy Task Key", systemImage: "doc.on.doc") {
                guard let key = model.details?.task.key.description else { return }
                Clipboard.copy(key)
            }
            Button(AppAction.copyBranchName.title, systemImage: "arrow.triangle.branch") {
                guard let task = model.details?.task else { return }
                Clipboard.copy(task.branchName)
                _Concurrency.Task { await model.branchNameWasCopied() }
            }
            Divider()
            Button(AppAction.moveToTrash.title, systemImage: "trash", role: .destructive) {
                _Concurrency.Task {
                    if await model.moveToTrash() { leave() }
                }
            }
        }
        .labelStyle(.iconOnly)
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(.trailing, Spacing.medium)
    }
}
#endif
