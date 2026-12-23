#if os(macOS)
import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The properties of the Task that are set, each a button that opens its menu, "Add" for the others, and the
/// links to Events, the Note and the Capture. No captions: the tooltip and VoiceOver name each one.
struct TaskPageProperties: View {
    enum Placement {
        /// One below the other, beside the text.
        case sidebar
        /// Side by side below the title, in a narrow window.
        case belowTitle
    }

    @Bindable var model: TaskPageModel
    let commands: CommandLayer
    let placement: Placement
    let openNote: ((Note.ID) -> Void)?
    @State private var editingEvent: EventForm?
    @State private var showsCapture = false

    var body: some View {
        layout {
            ForEach(model.setProperties) { property in
                if let content = content(of: property) {
                    button(.property(property)) { TaskPropertyLabel(content) }
                        .help(help(for: property))
                }
            }
            button(.add) {
                TrackerActionLabel("Add", icon: .symbol("plus"), color: .trackerTextSecondary)
            }
            .help("Set another property or schedule the Task")
            if hasLinks {
                if placement == .sidebar {
                    Divider()
                        .padding(.horizontal, Spacing.medium)
                        .padding(.vertical, Spacing.medium)
                }
                links
            }
        }
        // The buttons line up with the text they stand above.
        .padding(.leading, placement == .belowTitle ? -Spacing.medium : 0)
        .eventEditor($editingEvent, commands: commands, calendars: model.calendars) {
            await model.refreshEvents()
        }
    }

    private var layout: AnyLayout {
        switch placement {
        case .sidebar: AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.tiny))
        case .belowTitle: AnyLayout(WrappingLayout(spacing: Spacing.tiny))
        }
    }

    private func content(of property: EditableProperty) -> TaskPropertyContent? {
        model.details.flatMap {
            TaskPropertyContent(property, of: $0, in: model.statuses, project: model.project, on: .current())
        }
    }

    private func help(for property: EditableProperty) -> String {
        let keys = property.action.readableKeys.first.map { " (\($0))" } ?? ""
        let consequence = property == .project ? "\nThe Task gets a new key; the old one keeps working." : ""
        return property.name + keys + consequence
    }

    // MARK: Menus

    private func button(_ menu: TaskPageModel.Menu, label: () -> some View) -> some View {
        let isOpen = isOpen(menu)
        return Button { model.openMenu = menu } label: { label() }
            .buttonStyle(TrackerButtonStyle(isOpen: isOpen.wrappedValue))
            .popover(isPresented: isOpen, arrowEdge: placement == .sidebar ? .leading : .bottom) {
                if let open = model.openMenu {
                    // A new menu for each step of "Add".
                    TaskPageMenu(model: model, menu: open).id(open)
                }
            }
    }

    /// Whether the open menu belongs to this button. "Add" also holds the menus of properties that are not set.
    private func isOpen(_ menu: TaskPageModel.Menu) -> Binding<Bool> {
        Binding {
            guard let open = model.openMenu else { return false }
            return menu == .add ? model.isAtAddControl(open) : open == menu
        } set: { isPresented in
            if !isPresented { model.openMenu = nil }
        }
    }

    // MARK: Links

    private var hasLinks: Bool {
        model.details?.note != nil || model.captureSource != nil || hasEvents
    }

    private var hasEvents: Bool { !(model.details?.task.eventLinks ?? []).isEmpty }

    @ViewBuilder private var links: some View {
        ForEach(model.linkedEvents, id: \.link) { TaskPageEvent(linked: $0, model: model, editing: $editingEvent) }
        if hasEvents, model.linkedEvents.isEmpty, let message = model.calendarMessage {
            Text(message)
                .font(TextRole.callout.font)
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
                .padding(.horizontal, Spacing.medium)
        }
        if let note = model.details?.note {
            Button { openNote?(note.id) } label: {
                TrackerActionLabel(note.title, icon: .symbol("note.text"))
            }
            .buttonStyle(TrackerButtonStyle())
            .allowsHitTesting(openNote != nil)
            .help("The Note this Task came from")
            .accessibilityLabel("From Note: \(note.title)")
        }
        if let capture = model.captureSource {
            Button { showsCapture = true } label: {
                TrackerActionLabel("From Capture", icon: .symbol("waveform"))
            }
            .buttonStyle(TrackerButtonStyle(isOpen: showsCapture))
            .help("What you said when this Task was made")
            .popover(isPresented: $showsCapture, arrowEdge: placement == .sidebar ? .leading : .bottom) {
                TaskPageCapture(capture: capture)
            }
        }
    }
}

/// One menu of the page, made when it opens.
private struct TaskPageMenu: View {
    let model: TaskPageModel
    let menu: TaskPageModel.Menu
    @State private var content: PropertyMenuModel?

    var body: some View {
        Group {
            if let content {
                PropertyMenu(content) { choice in
                    _Concurrency.Task { await model.choose(choice, in: menu) }
                }
            }
        }
        .onAppear { content = model.menu(menu) }
    }
}

/// An Event the Task was scheduled in: opens it. A deleted one is struck through and can be removed.
private struct TaskPageEvent: View {
    let linked: LinkedEvent
    let model: TaskPageModel
    @Binding var editing: EventForm?

    var body: some View {
        if let event = linked.event {
            Button { editing = EventForm(editing: event) } label: {
                TrackerActionLabel(when(event.start, isAllDay: event.isAllDay), icon: .symbol("clock"))
            }
            .buttonStyle(TrackerButtonStyle())
            .help("Event “\(event.title)”")
            .accessibilityLabel("Event \(event.title), \(when(event.start, isAllDay: event.isAllDay))")
        } else {
            Button { _Concurrency.Task { await model.removeLink(linked.link) } } label: {
                HStack(spacing: Spacing.small) {
                    TrackerActionLabel(
                        when(linked.link.start, isAllDay: false), icon: .symbol("clock"), color: .trackerTextSecondary)
                        .strikethrough()
                    Image(systemName: "xmark")
                        .imageScale(.small)
                        .foregroundStyle(ColorRole.trackerTextSecondary.color)
                }
            }
            .buttonStyle(TrackerButtonStyle())
            .help("The Event “\(linked.link.title)” was deleted. Click to remove the link.")
            .accessibilityLabel("Remove the link to the deleted Event \(linked.link.title)")
        }
    }

    private func when(_ start: Date, isAllDay: Bool) -> String {
        let day = RelativeDays.current().short(Day(containing: start, in: .current))
        return isAllDay ? day : "\(day), \(start.formatted(date: .omitted, time: .shortened))"
    }
}

/// The words the Task was made from.
private struct TaskPageCapture: View {
    let capture: Capture

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Text(capture.transcript)
                .font(TextRole.body.font)
                .foregroundStyle(ColorRole.textTranscript.color)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Text(capture.createdAt.formatted(date: .abbreviated, time: .shortened))
                .font(TextRole.callout.font)
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
        }
        .padding(Spacing.largePlus)
        .frame(width: 300, alignment: .leading)
    }
}
#endif
