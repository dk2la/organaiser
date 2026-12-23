import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// A Task as a page of the iPhone: the title, the set properties, the Relations, the description, the Checklist items,
/// the subtasks and the timeline, on the same `TaskPageModel` as the Mac's page. A text is saved when its field is
/// left, the rest at once.
struct PhoneTaskPage: View {
    @State private var model: TaskPageModel
    @FocusState private var focus: PhoneTaskField?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    private let commands: CommandLayer
    /// Opens the page of another Task over this one.
    private let open: (OrganaiserCore.Task.ID) -> Void

    init(
        commands: CommandLayer, taskID: OrganaiserCore.Task.ID, commentDrafts: any CommentDraftStore,
        open: @escaping (OrganaiserCore.Task.ID) -> Void
    ) {
        self.commands = commands
        self.open = open
        _model = State(initialValue: TaskPageModel(
            commands: commands, taskID: taskID, commentDrafts: commentDrafts))
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ColorRole.background.color)
            .navigationTitle(model.details?.task.key.description ?? "Task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .sheet(item: sheet) { sheet in
                switch sheet {
                case .menu(let menu):
                    PropertySheet(menu) { choice in _Concurrency.Task { await model.choose(choice) } }
                        .id(menu.id)  // Each step of "Add" is a new list.
                case .schedule:
                    ScheduleTaskView(
                        title: model.details?.task.title ?? "", calendars: model.calendars,
                        message: model.calendarMessage
                    ) {
                        await model.schedule(calendarID: $0, start: $1, end: $2)
                    }
                }
            }
            .onChange(of: focus) { old, _ in save(old) }
            .onChange(of: scenePhase) {
                if scenePhase != .active { _Concurrency.Task { await model.saveChangedTexts() } }
            }
            .onDisappear { _Concurrency.Task { await model.saveTexts() } }
            .task { await model.follow() }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .loading: Color.clear
        case .shown: page
        case .inTrash: inTrash
        case .gone: ContentUnavailableView("This Task no longer exists", systemImage: "questionmark.square.dashed")
        }
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                errorMessage
                if let parent = model.parent { TaskPageParent(parent: parent, model: model, open: open) }
                PhoneTaskTitle(model: model, focus: $focus)
                PhoneTaskProperties(model: model, commands: commands)
                    .padding(.top, Spacing.medium)
                if !model.relations.isEmpty {
                    TaskPageRelations(model: model, open: open)
                        .padding(.leading, -Spacing.medium)
                        .padding(.top, Spacing.medium)
                }
                PhoneTaskDescription(model: model, focus: $focus)
                    .padding(.top, Spacing.large)
                PhoneTaskChecklist(model: model, focus: $focus)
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
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.xLarge)
            .padding(.top, Spacing.large)
        }
        .contentMargins(.bottom, CaptureButtonStyle.floatingContentClearance, for: .scrollContent)
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: Around the page

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if model.isBlocked, let key = model.details?.task.key.description {
            ToolbarItem(placement: .principal) {
                HStack(spacing: Spacing.medium) {
                    Text(key).font(TextRole.headline.font)
                    TaskPageBlockedMark()
                }
            }
        }
        if model.state == .shown {
            ToolbarItem(placement: .topBarTrailing) { menu }
        }
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            // The fields of the subtasks and the Comments keep their focus themselves.
            Button("Done") {
                UIApplication.shared.sendAction(
                    #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
        }
    }

    private var menu: some View {
        Menu("More", systemImage: "ellipsis") {
            Section(model.earlierKeys.map { "Earlier keys: \($0)" } ?? "") {
                Button("Copy Task Key", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = model.details?.task.key.description
                }
                Button(AppAction.copyBranchName.title, systemImage: "arrow.triangle.branch") {
                    guard let task = model.details?.task else { return }
                    Clipboard.copy(task.branchName)
                    _Concurrency.Task { await model.branchNameWasCopied() }
                }
            }
            Button(AppAction.moveToTrash.title, systemImage: "trash", role: .destructive) {
                _Concurrency.Task {
                    if await model.moveToTrash() { dismiss() }
                }
            }
        }
    }

    @ViewBuilder private var errorMessage: some View {
        if let message = model.errorMessage {
            HStack(spacing: Spacing.medium) {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(ColorRole.danger.color)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Dismiss", systemImage: "xmark") { model.errorMessage = nil }
                    .labelStyle(.iconOnly)
                    .frame(
                        minWidth: TrackerMetrics.current.minimumTarget, minHeight: TrackerMetrics.current.minimumTarget)
            }
            .font(TextRole.callout.font)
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

    // MARK: Sheets

    /// The menu of a property, or scheduling, which "Add" leads to. One sheet for both, so that it stays up between
    /// the steps and only its content changes.
    private enum Sheet: Identifiable {
        case menu(PropertyMenuModel)
        case schedule

        var id: Int { 0 }
    }

    private var sheet: Binding<Sheet?> {
        Binding {
            if model.isScheduling { return .schedule }
            return model.openMenu == nil ? nil : model.menuContent.map(Sheet.menu)
        } set: { sheet in
            guard sheet == nil else { return }
            model.openMenu = nil
            model.isScheduling = false
        }
    }

    // MARK: Saving

    /// Saves the field the user has just left.
    private func save(_ field: PhoneTaskField?) {
        _Concurrency.Task {
            switch field {
            case .title: await model.saveTitle()
            case .description: await model.saveDescription()
            case .item(let item): await model.saveItem(item)
            // Not when the field lost the focus because the user left the app.
            case .newItem: if scenePhase == .active { await model.addItem() }
            case nil: break
            }
        }
    }
}

/// The fields of the page that can have the keyboard focus.
enum PhoneTaskField: Hashable {
    case title
    case description
    case item(ChecklistItem.ID)
    case newItem
}

/// A Task in a sheet: opened from a Note, an Event or a Task link.
struct TaskDetailView: View {
    let commands: CommandLayer
    let taskID: OrganaiserCore.Task.ID
    @Environment(\.dismiss) private var dismiss
    /// The Tasks opened from this one.
    @State private var path: [OrganaiserCore.Task.ID] = []

    var body: some View {
        NavigationStack(path: $path) {
            page(taskID)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                }
                .navigationDestination(for: OrganaiserCore.Task.ID.self) { page($0) }
        }
    }

    private func page(_ id: OrganaiserCore.Task.ID) -> some View {
        PhoneTaskPage(commands: commands, taskID: id, commentDrafts: AppAdapters.current.commentDrafts) { other in
            // Back to a page that is open already instead of opening it twice.
            path = other == taskID ? [] : path.prefix { $0 != other } + [other]
        }
    }
}
