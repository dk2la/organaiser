import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The properties of the Task that are set, "Add" for the others, and the links to Events and the Note, side by side
/// below the title. A tap on a property opens its sheet.
struct PhoneTaskProperties: View {
    let model: TaskPageModel
    let commands: CommandLayer
    @State private var editingEvent: EventForm?
    @State private var openedNote: OpenedNote?

    private struct OpenedNote: Identifiable {
        let id: Note.ID
    }

    var body: some View {
        WrappingLayout(spacing: Spacing.medium, lineSpacing: 0) {
            ForEach(model.setProperties) { property in
                if let content = model.content(of: property) {
                    chip { model.openMenu = .property(property) } label: { TaskPropertyLabel(content) }
                        .accessibilityHint(property.action.title)
                }
            }
            links
            chip { model.openMenu = .add } label: {
                TrackerActionLabel("Add", icon: .symbol("plus"), color: .trackerTextSecondary)
            }
            .accessibilityLabel("Add property")
        }
        .eventEditor($editingEvent, commands: commands, calendars: model.calendars) {
            await model.refreshEvents()
        }
        .sheet(item: $openedNote) { note in
            NavigationStack {
                PhoneNote(commands: commands, noteID: note.id)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Close", systemImage: "xmark") { openedNote = nil }
                        }
                    }
            }
        }
    }

    private func chip(action: @escaping () -> Void, label: () -> some View) -> some View {
        Button(action: action) { label() }.buttonStyle(TrackerChipButtonStyle())
    }

    @ViewBuilder private var links: some View {
        ForEach(model.linkedEvents, id: \.link) { event($0) }
        if let note = model.details?.note {
            chip { openedNote = OpenedNote(id: note.id) } label: {
                TrackerActionLabel(note.title, icon: .symbol("note.text"))
            }
            .accessibilityLabel("From Note: \(note.title)")
        }
    }

    /// An Event the Task was scheduled in: opens it. A deleted one is struck through and can be removed.
    @ViewBuilder
    private func event(_ linked: LinkedEvent) -> some View {
        if let event = linked.event {
            let start = eventTime(event.start, isAllDay: event.isAllDay)
            chip { editingEvent = EventForm(editing: event) } label: {
                TrackerActionLabel(start, icon: .symbol("clock"))
            }
            .accessibilityLabel("Event \(event.title), \(start)")
        } else {
            Menu {
                Section("The Event “\(linked.link.title)” was deleted.") {
                    Button("Remove Link", systemImage: "xmark", role: .destructive) {
                        _Concurrency.Task { await model.removeLink(linked.link) }
                    }
                }
            } label: {
                TrackerActionLabel(
                    eventTime(linked.link.start, isAllDay: false), icon: .symbol("clock"), color: .trackerTextSecondary)
                    .strikethrough()
            }
            .buttonStyle(TrackerChipButtonStyle())
            .accessibilityLabel("Deleted Event \(linked.link.title)")
        }
    }
}

private struct PhoneNote: View {
    let commands: CommandLayer
    let noteID: Note.ID
    @Environment(\.dismiss) private var dismiss

    var body: some View { NoteView(commands: commands, noteID: noteID, close: { dismiss() }) }
}
