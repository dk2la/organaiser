import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Notes area: one flat list of Notes, searchable and filterable by Project, and a field to create one.
/// On the Mac the list sits beside the selected Note, as in the prototype; on the iPhone a Note opens on
/// its own screen.
struct NoteListView: View {
    @State private var model: NoteListModel
    @FocusState private var isNewNoteFieldFocused: Bool
    @Environment(AppNavigator.self) private var navigator: AppNavigator?
    /// The Note shown beside the list on the Mac.
    @State private var selectedNoteID: Note.ID?

    init(commands: CommandLayer) {
        _model = State(initialValue: NoteListModel(commands: commands))
    }

    var body: some View {
        content
            .navigationTitle("Notes")
            .searchable(text: $model.searchText, prompt: "Search Notes")
            .navigationDestination(for: NoteRoute.self) { route in
                NoteView(commands: model.commands, noteID: route.id)
            }
            .toolbar {
                ToolbarItem {
                    Picker("Show", selection: $model.filter) {
                        Text("All Notes").tag(NoteFilter.allNotes)
                        Text("Without Project").tag(NoteFilter.withoutProject)
                        if !model.projects.isEmpty {
                            Divider()
                            ForEach(model.projects) { project in
                                Text("\(project.name) (\(project.key))").tag(NoteFilter.project(id: project.id))
                            }
                        }
                    }
                    .pickerStyle(.menu)
                }
            }
            .task {
                await model.refresh()
                await model.followUpdates()
            }
            .onAreaRequest(navigator) { navigator in
                if navigator.take(.newNote) {
                    model.openedNoteID = nil
                    isNewNoteFieldFocused = true
                }
            }
    }

    #if os(macOS)
    /// The list column (prototype `.nlist`, 290 pt) and the selected Note beside it (`.ned`).
    private var content: some View {
        HStack(spacing: 0) {
            noteList
                .frame(width: 290)
            Divider()
            Group {
                if let selectedNoteID {
                    NoteView(commands: model.commands, noteID: selectedNoteID) { self.selectedNoteID = nil }
                        .id(selectedNoteID)
                } else {
                    Text(model.notes.isEmpty ? "No Note to show." : "Select a Note.")
                        .foregroundStyle(ColorRole.textSecondary.color)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(ColorRole.notePaper.color)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: model.openedNoteID) {
            // A new Note opens beside the list instead of on a screen of its own.
            if let id = model.openedNoteID {
                selectedNoteID = id
                model.openedNoteID = nil
            }
        }
        .onChange(of: model.notes) {
            if let selectedNoteID, !model.notes.contains(where: { $0.id == selectedNoteID }) {
                self.selectedNoteID = nil
            }
        }
    }
    #else
    private var content: some View {
        noteList
            .listStyle(.insetGrouped)
            .navigationDestination(item: $model.openedNoteID) { noteID in
                NoteView(commands: model.commands, noteID: noteID)
            }
    }
    #endif

    private var noteList: some View {
        List {
            Section {
                HStack {
                    let prompt = model.newNoteProjectKey.map { "New Note in \($0)" } ?? "New Note"
                    TextField(prompt, text: $model.newNoteTitle)
                        .focused($isNewNoteFieldFocused)
                        .onSubmit { _Concurrency.Task { await model.createNote() } }
                        .onChange(of: model.newNoteTitle) { model.errorMessage = nil }
                    Button("Add Note") { _Concurrency.Task { await model.createNote() } }
                }
                if let message = model.errorMessage {
                    Text(message)
                        .font(TextRole.callout.font)
                        .foregroundStyle(ColorRole.danger.color)
                }
            }
            Section {
                if model.notes.isEmpty {
                    Text(model.searchText.isEmpty ? "No Notes yet." : "No Notes match “\(model.searchText)”.")
                        .foregroundStyle(ColorRole.textSecondary.color)
                }
                ForEach(model.notes) { note in
                    row(for: note)
                        .contextMenu {
                            Button("Delete", role: .destructive) { _Concurrency.Task { await model.delete(note) } }
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) { _Concurrency.Task { await model.delete(note) } }
                        }
                }
            } footer: {
                #if os(iOS)
                if !model.notes.isEmpty {
                    Text(model.notes.count == 1 ? "1 Note" : "\(model.notes.count) Notes")
                        .frame(maxWidth: .infinity)
                }
                #endif
            }
        }
    }

    #if os(macOS)
    /// A row that selects its Note; the selected one is marked in the Note highlight (prototype `.nli.on`).
    private func row(for note: Note) -> some View {
        let isSelected = note.id == selectedNoteID
        return Button { selectedNoteID = note.id } label: {
            NoteRow(note: note, project: model.project(of: note))
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(isSelected ? ColorRole.noteSelected.color : nil)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
    #else
    private func row(for note: Note) -> some View {
        NavigationLink(value: NoteRoute(id: note.id)) {
            NoteRow(note: note, project: model.project(of: note))
        }
    }
    #endif
}

/// Opens a Note from a list.
struct NoteRoute: Hashable {
    let id: Note.ID
}

/// One Note in a list (prototype `.nli` / `.nrow`): its title, then its Project pill and the start of its
/// text on one line.
struct NoteRow: View {
    let note: Note
    let project: Project?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tiny) {
            Text(note.title)
                .font(TextRole.headline.font)
                .foregroundStyle(ColorRole.text.color)
                .lineLimit(1)
            let snippet = NoteSnippet.text(of: note.body)
            if project != nil || !snippet.isEmpty {
                HStack(spacing: Spacing.small) {
                    if let project {
                        Pill(project.name, style: .neutral)
                            .help("Project \(project.key)")
                    }
                    if !snippet.isEmpty {
                        Text(snippet)
                            .font(Self.snippetFont)
                            .foregroundStyle(ColorRole.textSecondary.color)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }
        }
        .padding(.vertical, Spacing.xSmall)
    }

    /// The prototype's snippet: 12 pt on the Mac, 13 pt on the iPhone.
    private static let snippetFont: Font = {
        #if os(macOS)
        TextRole.callout.font
        #else
        TextRole.footnote.font
        #endif
    }()
}
