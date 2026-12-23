import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// One epic as a page: its name, description, milestones and Tasks on the left, its other fields and the progress on
/// the right, or below the name in a narrow window. Everything is edited in place (see `EpicPageModel`).
struct EpicPageView: View {
    @State private var model: EpicPageModel
    @State private var width: CGFloat = 1000
    @State private var isDeleting = false
    @FocusState private var focus: EpicPageField?
    @Environment(\.scenePhase) private var scenePhase
    private let actions: Actions

    /// What the page asks the app for.
    struct Actions {
        var openTask: (OrganaiserCore.Task.ID) -> Void
        /// Opens the dialog for a new Task with these values.
        var newTask: (TaskFields) -> Void
        /// Shows the Tasks of the epic as a view of the Tracker.
        var showTasks: (Project.ID) -> Void
        /// Shows all epics of the Project.
        var openEpics: (Project.ID) -> Void
        var close: () -> Void
    }

    init(commands: CommandLayer, epicID: Epic.ID, actions: Actions) {
        self.actions = actions
        _model = State(initialValue: EpicPageModel(commands: commands, epicID: epicID))
    }

    private var showsSidebar: Bool { TaskPageMetrics.showsSidebar(width: width) }

    var body: some View {
        Group {
            switch model.state {
            case .loading: Color.clear
            case .shown: page
            case .gone: ContentUnavailableView("This epic no longer exists", systemImage: "square.stack.3d.up.slash")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ColorRole.background.color)
        .navigationTitle(barTitle)
        .toolbar { toolbar }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(of: focus) { old, _ in save(old) }
        .onDisappear { _Concurrency.Task { await model.saveTexts() } }
        #if os(macOS)
        .savesBeforeQuitting(with: model.commands) { model.unsavedCommands }
        #else
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: scenePhase) {
            guard scenePhase == .background else { return }  // The app may end there without another word.
            focus = nil
            _Concurrency.Task { await model.saveTexts() }
        }
        #endif
        .task { await model.follow() }
        .confirmationDialog("Delete “\(model.details?.epic.name ?? "")”?", isPresented: $isDeleting) {
            Button("Delete Epic", role: .destructive) {
                _Concurrency.Task {
                    if await model.delete() { actions.close() }
                }
            }
        } message: {
            Text(EpicTexts.deleting)
        }
    }

    /// On the iPhone the name stands right below the bar.
    private var barTitle: String {
        #if os(macOS)
        model.details?.epic.name ?? "Epic"
        #else
        "Epic"
        #endif
    }

    // The measures of the page of a Task on each platform.
    #if os(macOS)
    private var textInset: CGFloat { showsSidebar ? TaskPageMetrics.textInset : TaskPageMetrics.narrowTextInset }
    private let topInset = TaskPageMetrics.sectionSpacing
    private let titleFont = TaskPageMetrics.titleFont.font
    #else
    private let textInset = Spacing.xLarge
    private let topInset = Spacing.large
    private let titleFont = TextRole.title2.font.weight(.semibold)
    #endif

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        #if os(iOS)
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button("Done") { focus = nil }
        }
        #endif
        ToolbarItem {
            Button("Show as View", systemImage: "list.bullet") {
                if let project = model.project { actions.showTasks(project.id) }
            }
                .help("Show the Tasks as a list or a board, with filters and the keyboard")
                .disabled(model.state != .shown)
        }
        ToolbarItem {
            Menu("More", systemImage: "ellipsis") {
                if let project = model.project {
                    Button("All Epics of \(project.name)") { actions.openEpics(project.id) }
                    Divider()
                }
                Button("Delete Epic…", role: .destructive) { isDeleting = true }
            }
            .menuIndicator(.hidden)
            .disabled(model.state != .shown)
        }
    }

    private var page: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let message = model.errorMessage {
                        SettingsErrorMessage(message) { model.errorMessage = nil }
                            .font(TextRole.callout.font)
                            .padding(.bottom, Spacing.large)
                    }
                    title
                    if !showsSidebar {
                        EpicFields(model: model, isBesideText: false).padding(.top, Spacing.large)
                    }
                    EpicDescription(text: $model.description.text, focus: $focus)
                        .padding(.top, Spacing.large)
                    EpicStages(model: model, focus: $focus, actions: actions)
                        .padding(.top, TaskPageMetrics.sectionSpacing)
                        #if os(iOS)
                        .padding(.horizontal, -textInset)  // From edge to edge, like the lists of the Tracker.
                        #endif
                }
                .frame(maxWidth: TaskPageMetrics.textWidth, alignment: .leading)
                .padding(.horizontal, textInset)
                .padding(.top, topInset)
                .padding(.bottom, TaskPageMetrics.sectionSpacing)
                .frame(maxWidth: .infinity)
            }
            if showsSidebar {
                Divider()
                ScrollView {
                    EpicFields(model: model, isBesideText: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Spacing.medium)
                        .padding(.vertical, Spacing.xLarge)
                }
                .frame(width: TaskPageMetrics.sidebarWidth)
            }
        }
    }

    private var title: some View {
        TextField("Name", text: $model.name.text, axis: .vertical)
            .textFieldStyle(.plain)
            .font(titleFont)
            .foregroundStyle(ColorRole.text.color)
            .focused($focus, equals: .name)
            .onSubmit { focus = nil }
            .endsOnReturn($model.name.text) { focus = nil }
            .onKeyPress(.escape) {
                focus = nil
                return .handled
            }
    }

    /// Saves the field the user has just left. The fields of milestones save themselves.
    private func save(_ field: EpicPageField?) {
        _Concurrency.Task {
            switch field {
            case .name: await model.saveName()
            case .description: await model.saveDescription()
            case .newMilestone: await model.addMilestone()
            case .milestone, .milestoneDescription, nil: break
            }
        }
    }
}

/// The fields of the page that can have the keyboard focus.
enum EpicPageField: Hashable {
    case name
    case description
    case milestone(Milestone.ID)
    case milestoneDescription(Milestone.ID)
    case newMilestone
}

/// The description: rendered Markdown that turns into its source while the user is in it.
private struct EpicDescription: View {
    @Binding var text: String
    let focus: FocusState<EpicPageField?>.Binding
    @State private var isEditing = false

    var body: some View {
        Group {
            if isEditing || text.isEmpty {
                TextField("Add description…", text: $text, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(TextRole.body.font)
                    .lineSpacing(MarkdownStyle.lineSpacing)
                    .focused(focus, equals: .description)
                    .onKeyPress(.return) {
                        // Return is a new line here, not the end.
                        #if os(macOS)
                        NSApp.sendAction(
                            #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)), to: nil, from: nil)
                        return .handled
                        #else
                        return .ignored
                        #endif
                    }
                    .onKeyPress(.escape) {
                        focus.wrappedValue = nil
                        return .handled
                    }
            } else {
                MarkdownView(markdown: text, letsClicksThrough: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: edit)
                    .accessibilityAction(named: "Edit Description", edit)
            }
        }
        .onChange(of: focus.wrappedValue) { isEditing = focus.wrappedValue == .description }
    }

    private func edit() {
        isEditing = true
        _Concurrency.Task { focus.wrappedValue = .description }  // Once the field is there.
    }
}
