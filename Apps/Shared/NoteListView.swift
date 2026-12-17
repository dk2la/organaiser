import OrganaiserCore
import SwiftUI

/// The Notes area: one flat list of Notes, searchable and filterable by Project, and a field to create one.
struct NoteListView: View {
    @State private var model: NoteListModel
    @FocusState private var isNewNoteFieldFocused: Bool
    @Environment(AppNavigator.self) private var navigator: AppNavigator?

    init(commands: CommandLayer) {
        _model = State(initialValue: NoteListModel(commands: commands))
    }

    var body: some View {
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
                        .font(.callout)
                        .foregroundStyle(.red)
                }
            }
            Section {
                if model.notes.isEmpty {
                    Text(model.searchText.isEmpty ? "No Notes yet." : "No Notes match “\(model.searchText)”.")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.notes) { note in
                    NavigationLink(value: NoteRoute(id: note.id)) {
                        NoteRow(note: note, project: model.project(of: note))
                    }
                    .contextMenu {
                        Button("Delete", role: .destructive) { _Concurrency.Task { await model.delete(note) } }
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { _Concurrency.Task { await model.delete(note) } }
                    }
                }
            }
        }
        .navigationTitle("Notes")
        .searchable(text: $model.searchText, prompt: "Search Notes")
        .navigationDestination(for: NoteRoute.self) { route in
            NoteView(commands: model.commands, noteID: route.id)
        }
        .navigationDestination(item: $model.openedNoteID) { noteID in
            NoteView(commands: model.commands, noteID: noteID)
        }
        .toolbar {
            ToolbarItem {
                Picker("Show", selection: $model.filter) {
                    Text("All Notes").tag(NoteFilter.allNotes)
                    Text("Without Project").tag(NoteFilter.withoutProject)
                    if !model.projects.isEmpty {
                        Divider()
                        ForEach(model.projects) { project in
                            Text("\(project.name) (\(project.key))").tag(NoteFilter.project(key: project.key))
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
}

/// Opens a Note from a list.
struct NoteRoute: Hashable {
    let id: Note.ID
}

/// One Note in a list: its title, its Project and the start of its text.
struct NoteRow: View {
    let note: Note
    let project: Project?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(note.title)
                    .font(.headline)
                Spacer()
                if let project {
                    Text(project.key)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
            if !note.body.isEmpty {
                Text(note.body)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
    }
}
