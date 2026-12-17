import OrganaiserCore
import SwiftUI

/// One Note: its Markdown rendered, or a form to edit its title, Project and text.
struct NoteView: View {
    @State private var model: NoteModel
    @Environment(\.dismiss) private var dismiss

    init(commands: CommandLayer, noteID: Note.ID) {
        _model = State(initialValue: NoteModel(commands: commands, noteID: noteID))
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
        .task {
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
                }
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
