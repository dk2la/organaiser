import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Notes area: one flat list of Notes, searchable and filterable by Project, and the open Note. On the Mac the
/// Note is beside the list; on the iPhone it has its own screen.
struct NoteListView: View {
    @State private var model: NoteListModel
    @Environment(AppNavigator.self) private var navigator: AppNavigator?

    init(commands: CommandLayer) {
        #if os(macOS)
        let keepsNoteOpen = true
        #else
        let keepsNoteOpen = false
        #endif
        _model = State(initialValue: NoteListModel(commands: commands, keepsNoteOpen: keepsNoteOpen))
    }

    var body: some View {
        content
            #if os(macOS)
            .screenBar(barTitle)
            .onChange(of: navigator?.noteProject, initial: true) { _, project in
                model.filter = project.map { .project(id: $0) } ?? .allNotes
            }
            #else
            .navigationTitle("Notes")
            .searchable(text: $model.searchText, prompt: "Search Notes")
            .toolbar {
                ToolbarItem { filter }
                ToolbarItem(placement: .primaryAction) {
                    Button(AppAction.newNote.title, systemImage: "square.and.pencil") { model.startNote() }
                        .help(AppAction.newNote.tooltip)
                }
            }
            #endif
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
            .onAreaRequest(navigator) { navigator in
                if navigator.take(.newNote) { model.startNote() }
            }
    }

    private var filter: some View {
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

    private func delete(_ id: Note.ID) {
        _Concurrency.Task { await model.delete(id) }
    }

    private var emptyText: String {
        model.searchText.isEmpty ? "No Notes here." : "No Notes match “\(model.searchText)”."
    }

    @ViewBuilder private var errorText: some View {
        if let message = model.errorMessage {
            Text(message)
                .font(TextRole.callout.font)
                .foregroundStyle(ColorRole.danger.color)
        }
    }

    #if os(macOS)
    /// "Notes" or "Notes · Organaiser".
    private var barTitle: String {
        guard let id = navigator?.noteProject, let project = model.projects.first(where: { $0.id == id }) else {
            return "Notes"
        }
        return "Notes · \(project.name)"
    }

    private var content: some View {
        HStack(spacing: 0) {
            list.frame(width: NoteStyle.listColumnWidth)
            .edgeLine(.trailing)
            Group {
                if let page = model.page {
                    NotePageView(page: page, onEscape: { model.leaveText() }, delete: { delete(page.noteID) })
                        .id(page.noteID)
                } else {
                    noNote
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(ColorRole.background.color)
    }

    private var noNote: some View {
        VStack(spacing: Spacing.mediumPlus) {
            Text("Press C and start writing.")
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
            Button(AppAction.newNote.title) { model.startNote() }
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                errorText.padding(Spacing.medium)
                if model.shownNotes.isEmpty {
                    Text(emptyText)
                        .foregroundStyle(ColorRole.trackerTextSecondary.color)
                        .padding(Spacing.medium)
                }
                ForEach(model.shownNotes) { note in
                    NoteListRow(
                        note: note, project: model.project(of: note), isOpen: note.id == model.page?.noteID
                    ) { model.open(note.id) }
                        .contextMenu {
                            Button("Move to Trash", role: .destructive) { delete(note.id) }
                        }
                }
            }
            .padding(Spacing.small)
        }
    }
    #else
    private var content: some View {
        List {
            errorText
            if model.shownNotes.isEmpty {
                Text(emptyText)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
                    .listRowSeparator(.hidden)
            }
            ForEach(model.shownNotes) { note in
                Button { model.open(note.id) } label: {
                    NoteRow(note: note, project: model.project(of: note))
                }
                .swipeActions { trashButton(note) }
                .contextMenu { trashButton(note) }
            }
        }
        .listStyle(.plain)
        .navigationDestination(item: Binding {
            model.page.map(OpenNote.init)
        } set: {
            if $0 == nil { model.close() }
        }) { open in
            NotePageView(page: open.page, onEscape: { model.leaveText() }, delete: { delete(open.page.noteID) })
        }
    }

    private func trashButton(_ note: Note) -> some View {
        Button("Move to Trash", systemImage: "trash", role: .destructive) { delete(note.id) }
    }
    #endif
}

#if os(macOS)
/// A row of the Mac list; the open Note is marked like the highlighted Task in the Tracker.
private struct NoteListRow: View {
    let note: Note
    let project: Project?
    let isOpen: Bool
    let open: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            NoteRow(note: note, project: project)
                .padding(.horizontal, Spacing.mediumPlus)
                .padding(.vertical, Spacing.xSmall)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background {
            if isOpen || isHovered {
                RoundedRectangle(cornerRadius: Radius.control)
                    .fill((isOpen ? ColorRole.trackerHighlight : .trackerHover).color)
            }
        }
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}
#else
/// The Note on its own screen. It keeps the page while the screen slides away.
private struct OpenNote: Hashable {
    let page: NotePageModel

    static func == (lhs: OpenNote, rhs: OpenNote) -> Bool { lhs.page === rhs.page }
    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(page)) }
}
#endif

/// One Note in a list (prototype `.n`): its title and when it changed, then its Project key and the start of its text
/// on one line.
struct NoteRow: View {
    let note: Note
    let project: Project?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tiny) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                Text(note.title.isEmpty ? AppAction.newNote.title : note.title)
                    .font(TextRole.body.font.weight(.medium))
                    .foregroundStyle(ColorRole.text.color)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(RelativeDays.current().moment(note.updatedAt))
                    .font(Self.style.snippetFont.font)
            }
            Text(details)
                .font(Self.style.snippetFont.font)
        }
        .foregroundStyle(ColorRole.trackerTextSecondary.color)
        .lineLimit(1)
        .padding(.vertical, Spacing.xSmall)
        .accessibilityElement(children: .combine)
    }

    private var details: String {
        let snippet = NoteSnippet.text(of: note.body)
        return [project?.key, snippet.isEmpty ? "No text yet" : snippet].compactMap(\.self).joined(separator: " · ")
    }

    private static let style = NoteStyle.for(.current)
}
