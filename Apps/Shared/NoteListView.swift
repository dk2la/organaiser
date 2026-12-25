import OrganaiserCore
import OrganaiserDesign
import SwiftUI

#if os(macOS)
/// The Notes area (redesign prototype `.notes`): the list of Notes and beside it the open one. The keys and the command
/// palette act on it through `NoteActions`.
struct NoteListView: View {
    private let actions: TaskActionsModel
    private let navigator: AppNavigator
    @State private var screen: NoteActions
    @FocusState private var isSearchFocused: Bool

    private var model: NoteListModel { screen.notes }

    init(actions: TaskActionsModel, navigator: AppNavigator) {
        self.actions = actions
        self.navigator = navigator
        let notes = NoteListModel(
            commands: actions.tracker.commands, keepsNoteOpen: true, openNote: navigator.lastNote,
            filter: navigator.noteFilter)
        _screen = State(initialValue: NoteActions(notes: notes, actions: actions))
    }

    var body: some View {
        HStack(spacing: 0) {
            list
                .frame(width: NoteStyle.listColumnWidth)
                .frame(maxHeight: .infinity)
                .edgeLine(.trailing)
            openNote.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(ColorRole.background.color)
        .screenBar(barTitle)
        .onAppear { actions.screen = screen }
        .task {
            #if DEBUG
            if let demo = Demo.current {
                await model.refresh()
                demo.openNote(in: model)
            }
            #endif
            await model.follow()
        }
        .onChange(of: model.page?.isAbandoned) { model.closeAbandoned() }
        .onChange(of: model.page?.noteID, initial: true) { navigator.lastNote = model.page?.noteID }
        // The sidebar and this screen change the same filter.
        .onChange(of: navigator.noteFilter) { model.filter = navigator.noteFilter }
        .onChange(of: model.filter) { navigator.noteFilter = model.filter }
        .onAreaRequest(navigator) { navigator in
            if navigator.take(.newNote) { model.startNote() }
            if let note = navigator.takeShownNote() { model.reveal(note) }
            if let note = navigator.takeNoteToFindIn() {
                model.reveal(note)
                screen.find(in: [note])
            }
        }
    }

    /// "Notes" or "Notes · Organaiser".
    private var barTitle: String {
        switch model.filter {
        case .allNotes: "Notes"
        case .withoutProject: "Notes · No Project"
        case .project: model.filteredProject.map { "Notes · \($0.name)" } ?? "Notes"
        }
    }

    // MARK: The open Note

    @ViewBuilder private var openNote: some View {
        if let page = model.page {
            let id = page.noteID
            NotePageView(page: page, handlers: NotePageView.Handlers(
                leaveText: { model.leaveText() },
                pickProject: { screen.pickProject(for: [id]) },
                find: { screen.find(in: [id]) },
                finishDictation: { screen.finishDictation() },
                delete: { screen.moveToTrash([id]) },
                addAll: { screen.addAll(page.found) },
                open: { row in _Concurrency.Task { await screen.open(row) } },
                isNotesScreen: true))
                .id(id)
        } else if model.isLoaded {
            VStack(spacing: Spacing.mediumPlus) {
                Text("Press C and start writing.")
                    .foregroundStyle(ColorRole.textSecondary.color)
                    .frame(height: 21)
                Button("New note") { model.startNote() }
                    .buttonStyle(AppButtonStyle())
            }
        }
    }

    // MARK: The list

    private var list: some View {
        VStack(spacing: 0) {
            if model.isSearching { searchField }
            if let message = model.errorMessage {
                Text(message)
                    .font(TextRole.callout.font)
                    .foregroundStyle(ColorRole.danger.color)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Spacing.xLarge)
                    .padding(.top, Spacing.medium)
            }
            if model.shownNotes.isEmpty { emptyList } else { rows }
        }
    }

    private var emptyList: some View {
        Text(model.isLoaded ? emptyText : "")
            .foregroundStyle(ColorRole.textSecondary.color)
            .multilineTextAlignment(.center)
            .padding(Spacing.small)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyText: String {
        model.searchText.isEmpty ? "No notes here. Press C to write one." : "No notes match “\(model.searchText)”."
    }

    private var rows: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.shownNotes) { row($0) }
                }
                .padding(Spacing.small)
            }
            .onChange(of: model.page?.noteID, initial: true) { _, id in
                if let id { scroll.scrollTo(id) }
            }
        }
    }

    private func row(_ note: Note) -> some View {
        NoteRow(
            NoteRowContent(note, projectKey: model.project(of: note)?.key, now: .now, days: .current()),
            isOpen: note.id == model.page?.noteID, isMarked: model.isMarked(note.id))
            .onTapGesture {
                let flags = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
                if flags.contains(.command) { model.toggleMark(note.id) } else { model.choose(note.id) }
            }
            .contextMenu {
                // For all that are marked, when this one is.
                let ids = model.isMarked(note.id) ? model.target : [note.id]
                Button(AppAction.moveToProject.title) { screen.pickProject(for: ids) }
                Button(AppAction.findTasks.title) { screen.find(in: ids) }
                Divider()
                Button(AppAction.moveToTrash.title, role: .destructive) { screen.moveToTrash(ids) }
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.choose(note.id) }
    }

    // MARK: Search

    /// The prototype has no search in the list. The field is a quiet row on top of it, only while the user searches.
    private var searchField: some View {
        HStack(spacing: Spacing.medium) {
            AppIcon(.search)
                .foregroundStyle(ColorRole.textSecondary.color)
            TextField("Search Notes", text: Bindable(model).searchText)
                .textFieldStyle(.plain)
                .focused($isSearchFocused)
                .onKeyPress(.upArrow) { move(by: -1) }
                .onKeyPress(.downArrow) { move(by: 1) }
                .onKeyPress(.escape) {
                    model.endSearch()
                    return .handled
                }
                .onSubmit {
                    model.openFirstFound()
                    isSearchFocused = false
                }
        }
        .padding(.horizontal, Spacing.mediumPlus)
        .frame(height: 34)
        .overlay {
            RoundedRectangle(cornerRadius: Radius.control).strokeBorder(ColorRole.separator.color)
        }
        .padding([.horizontal, .top], Spacing.small)
        .onAppear { isSearchFocused = true }
        .onChange(of: model.searches) { isSearchFocused = true }
    }

    private func move(by step: Int) -> KeyPress.Result {
        model.moveHighlight(by: step)
        return .handled
    }
}
#else
/// The Notes area of the iPhone: the list of Notes, searchable and filterable by Project. An open Note has its own
/// screen.
struct NoteListView: View {
    @State private var model: NoteListModel
    /// The Note whose Project the user chooses after a swipe.
    @State private var movedNote: Note?
    @Environment(AppNavigator.self) private var navigator: AppNavigator?

    init(commands: CommandLayer) {
        _model = State(initialValue: NoteListModel(commands: commands, keepsNoteOpen: false))
    }

    var body: some View {
        list
            .navigationTitle("Notes")
            .searchable(text: $model.searchText, prompt: "Search Notes")
            .toolbar {
                ToolbarItem { filter }
                ToolbarItem(placement: .primaryAction) {
                    Button(AppAction.newNote.title, systemImage: "square.and.pencil") { model.startNote() }
                }
            }
            .task {
                #if DEBUG
                if let demo = Demo.current {
                    await model.refresh()
                    demo.openNote(in: model)
                }
                #endif
                await model.follow()
            }
            .onChange(of: model.page?.isAbandoned) { model.closeAbandoned() }
            .onAreaRequest(navigator, perform: answer)
            // A Note of quick entry goes into the Project the user looks at.
            .onChange(of: model.filter) { navigator?.noteFilter = model.filter }
    }

    private func answer(_ navigator: AppNavigator) {
        if navigator.take(.newNote) { model.startNote() }
        if let note = navigator.takeShownNote() { model.reveal(note) }
        if let note = navigator.takeNoteToFindIn() {
            model.reveal(note)
            // Not waited for: it goes on when the user leaves this screen. The page tells what came of it.
            _Concurrency.Task { _ = await model.find(in: [note]) }
        }
    }

    /// An icon like that of the Tracker; what is filtered by is checked in the menu.
    private var filter: some View {
        Menu("Show", systemImage: "line.3.horizontal.decrease") {
            Picker("Show", selection: $model.filter) {
                Text("All Notes").tag(NoteFilter.allNotes)
                Text("No Project").tag(NoteFilter.withoutProject)
                if !model.projects.isEmpty {
                    Divider()
                    ForEach(model.projects) { project in
                        Text("\(project.name) (\(project.key))").tag(NoteFilter.project(id: project.id))
                    }
                }
            }
        }
    }

    private var list: some View {
        List {
            if let message = model.errorMessage {
                Text(message)
                    .font(TextRole.callout.font)
                    .foregroundStyle(ColorRole.danger.color)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            if model.isLoaded, model.shownNotes.isEmpty {
                Text(model.searchText.isEmpty ? "No notes here." : "No notes match “\(model.searchText)”.")
                    .foregroundStyle(ColorRole.textSecondary.color)
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            ForEach(model.shownNotes) { row($0) }
                .listRowBackground(Color.clear)
                .listRowSeparatorTint(ColorRole.separator.color)
        }
        .listStyle(.plain)
        .contentMargins(.bottom, CaptureButtonStyle.floatingContentClearance, for: .scrollContent)
        .screenBackground()
        .confirmationDialog(
            AppAction.moveToProject.name,
            isPresented: Binding { movedNote != nil } set: { if !$0 { movedNote = nil } },
            titleVisibility: .visible, presenting: movedNote, actions: projectButtons)
        .navigationDestination(item: Binding {
            model.page.map(OpenNote.init)
        } set: {
            if $0 == nil { model.close() }
        }) { open in
            PlainNotePage(
                page: open.page, leaveText: { model.leaveText() }, openNote: { model.reveal($0) },
                delete: { moveToTrash(open.page.noteID) })
                // Another Note in its place starts anew.
                .id(open)
                // The list below gets no requests while a Note covers it.
                .onAreaRequest(navigator, perform: answer)
        }
    }

    private func row(_ note: Note) -> some View {
        Button { model.open(note.id) } label: {
            NoteRow(NoteRowContent(note, projectKey: model.project(of: note)?.key, now: .now, days: .current()))
        }
        .swipeActions {
            trashButton(note)
            Button("Project", systemImage: "folder") { movedNote = note }
                .tint(ColorRole.accent.color)
        }
        .contextMenu {
            Button(AppAction.moveToProject.title, systemImage: "folder") { movedNote = note }
            trashButton(note)
        }
    }

    private func trashButton(_ note: Note) -> some View {
        Button(AppAction.moveToTrash.title, systemImage: "trash", role: .destructive) { moveToTrash(note.id) }
    }

    @ViewBuilder private func projectButtons(_ note: Note) -> some View {
        if note.projectID != nil { Button("No Project") { move(note, to: nil) } }
        ForEach(model.projects.filter { $0.id != note.projectID }) { project in
            Button("\(project.name) (\(project.key))") { move(note, to: project.key) }
        }
    }

    private func move(_ note: Note, to key: String?) {
        _Concurrency.Task { await model.setProject([note.id], key: key) }
    }

    private func moveToTrash(_ id: Note.ID) {
        _Concurrency.Task { await model.moveToTrash([id]) }
    }
}

/// The Note on its own screen. It keeps the page while the screen slides away.
private struct OpenNote: Hashable {
    let page: NotePageModel

    static func == (lhs: OpenNote, rhs: OpenNote) -> Bool { lhs.page === rhs.page }
    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(page)) }
}
#endif
