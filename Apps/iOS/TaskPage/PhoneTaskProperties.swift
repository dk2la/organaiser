import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The properties of the Task that are set, "Add" for the others, and the links to Events, the Note and the
/// Capture, side by side below the title. A tap on a property opens its sheet.
struct PhoneTaskProperties: View {
    let model: TaskPageModel
    let commands: CommandLayer
    @State private var editingEvent: EventForm?
    @State private var openLink: LinkSheet?

    private enum LinkSheet: Identifiable {
        case note(Note.ID)
        case capture(Capture)

        var id: UUID {
            switch self {
            case .note(let id): id
            case .capture(let capture): capture.id
            }
        }
    }

    var body: some View {
        WrappingLayout(spacing: Spacing.medium, lineSpacing: 0) {
            ForEach(model.setProperties) { property in
                if let content = content(of: property) {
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
        .sheet(item: $openLink) { link in
            NavigationStack {
                Group {
                    switch link {
                    case .note(let id): NoteView(commands: commands, noteID: id)
                    case .capture(let capture): PhoneTaskCapture(capture: capture)
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Close", systemImage: "xmark") { openLink = nil }
                    }
                }
            }
        }
    }

    private func chip(action: @escaping () -> Void, label: () -> some View) -> some View {
        Button(action: action) { label() }.buttonStyle(TrackerChipButtonStyle())
    }

    private func content(of property: EditableProperty) -> TaskPropertyContent? {
        model.details.flatMap {
            TaskPropertyContent(property, of: $0, in: model.statuses, project: model.project, on: .current())
        }
    }

    @ViewBuilder private var links: some View {
        ForEach(model.linkedEvents, id: \.link) { event($0) }
        if let note = model.details?.note {
            chip { openLink = .note(note.id) } label: {
                TrackerActionLabel(note.title, icon: .symbol("note.text"))
            }
            .accessibilityLabel("From Note: \(note.title)")
        }
        if let capture = model.captureSource {
            chip { openLink = .capture(capture) } label: {
                TrackerActionLabel("From Capture", icon: .symbol("waveform"))
            }
        }
    }

    /// An Event the Task was scheduled in: opens it. A deleted one is struck through and can be removed.
    @ViewBuilder
    private func event(_ linked: LinkedEvent) -> some View {
        if let event = linked.event {
            let start = when(event.start, isAllDay: event.isAllDay)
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
                    when(linked.link.start, isAllDay: false), icon: .symbol("clock"), color: .trackerTextSecondary)
                    .strikethrough()
            }
            .buttonStyle(TrackerChipButtonStyle())
            .accessibilityLabel("Deleted Event \(linked.link.title)")
        }
    }

    private func when(_ start: Date, isAllDay: Bool) -> String {
        let day = RelativeDays.current().short(Day(containing: start, in: .current))
        return isAllDay ? day : "\(day), \(start.formatted(date: .omitted, time: .shortened))"
    }
}

/// The words the Task was made from.
private struct PhoneTaskCapture: View {
    let capture: Capture

    var body: some View {
        List {
            Text(capture.transcript)
                .font(TextRole.body.font)
                .foregroundStyle(ColorRole.text.color)
                .textSelection(.enabled)
            Text(capture.createdAt.formatted(date: .abbreviated, time: .shortened))
                .font(TextRole.footnote.font)
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
        }
        .navigationTitle("Capture")
        .navigationBarTitleDisplayMode(.inline)
    }
}
