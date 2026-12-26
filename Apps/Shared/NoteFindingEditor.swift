import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The fields of a row under a Note, open in its place: the title, and the rest as chips. Return saves them and Escape
/// leaves the row as it was.
struct NoteFindingEditor: View {
    @Bindable var found: NoteFindingsModel
    @FocusState private var isTitleFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Spacing.mediumPlus) {
                AppIcon(type.style.symbol)
                    .foregroundStyle(ColorRole.textSecondary.color)
                TextField("Title", text: title)
                    .textFieldStyle(.plain)
                    .font(TextRole.body.font)
                    .focused($isTitleFocused)
                    .onSubmit(save)
                    .onKeyPress(.escape) {
                        found.cancelEdit()
                        return .handled
                    }
                Button("Cancel", action: found.cancelEdit)
                    .buttonStyle(AppButtonStyle(isQuiet: true))
                Button(Self.saveTitle, action: save)
                    .buttonStyle(AppButtonStyle())
            }
            .frame(minHeight: 44)
            WrappingLayout(spacing: Spacing.xSmall) {
                typeChip
                switch found.draft {
                case .createTask(let task)?: taskChips(task)
                case .createEvent(let event)?: eventChips(event)
                case .createNote(let note)?:
                    projectMenu(change(note, \.projectKey, ProposedCommand.createNote), key: note.projectKey)
                case .createProject(let project)?: projectChips(project)
                case nil: EmptyView()
                }
            }
            .buttonStyle(ChipButtonStyle())
            // The icon of the first chip begins under the title.
            .padding(.leading, 18)
        }
        .padding(.horizontal, Spacing.mediumPlus)
        .padding(.bottom, Spacing.medium)
        .rowSurface(isOn: true)
        .onAppear { isTitleFocused = true }
    }

    private var type: ProposalType { found.draft?.type ?? .task }

    private func save() { _Concurrency.Task { await found.saveEdit() } }

    private var title: Binding<String> {
        Binding {
            found.draft?.title ?? ""
        } set: { title in
            switch found.draft {
            case .createTask(var task)?:
                task.title = title
                found.draft = .createTask(task)
            case .createEvent(var event)?:
                event.title = title
                found.draft = .createEvent(event)
            case .createNote(var note)?:
                note.title = title
                found.draft = .createNote(note)
            case .createProject(var project)?:
                project.name = title
                found.draft = .createProject(project)
            case nil: break
            }
        }
    }

    private var typeChip: some View {
        menu(type.name, systemImage: type.style.symbol, help: "Type") {
            Picker("Type", selection: Binding { type } set: { found.changeDraft(to: $0) }) {
                ForEach(found.draftTypes, id: \.self) { Text($0.name).tag($0) }
            }
        }
    }

    private func change<Command, Value>(
        _ command: Command, _ field: WritableKeyPath<Command, Value>, _ make: @escaping (Command) -> ProposedCommand
    ) -> Binding<Value> {
        Binding {
            command[keyPath: field]
        } set: { value in
            var command = command
            command[keyPath: field] = value
            found.draft = make(command)
        }
    }

    private func projectMenu(_ selection: Binding<String?>, key: String?) -> some View {
        let project = found.choices.projects.first { $0.key == key }
        return menu(project?.name ?? key ?? "No Project", systemImage: "folder", help: "Project") {
            Picker("Project", selection: selection) {
                Text("No Project").tag(String?.none)
                ForEach(found.choices.projects) { project in
                    Text("\(project.name) (\(project.key))").tag(Optional(project.key))
                }
            }
        }
    }

    // MARK: A Project

    /// Its starter Tasks come with it; they can be changed once it is there.
    private func projectChips(_ project: CreateProject) -> some View {
        TextField("Project key", text: change(project, \.key, ProposedCommand.createProject))
            .textFieldStyle(.roundedBorder)
            .font(ControlFont.small)
            .frame(width: 100)
            .onSubmit(save)
            .help("Project key")
    }

    // MARK: A Task

    @ViewBuilder private func taskChips(_ task: CreateTask) -> some View {
        DayChip(
            name: "Planned date", systemImage: "sun.max", day: change(task, \.plannedDate, ProposedCommand.createTask))
        DayChip(
            name: "Deadline", systemImage: "calendar", day: change(task, \.deadline, ProposedCommand.createTask),
            prefix: "due ")
        projectMenu(change(task, \.projectKey, ProposedCommand.createTask), key: task.projectKey)
    }

    // MARK: An Event

    @ViewBuilder private func eventChips(_ event: CreateEvent) -> some View {
        DayChip(
            name: "Day", systemImage: "calendar",
            day: Binding { Day(containing: event.start, in: .current) } set: { day in
                if let day { change(event) { $0.move(to: day, in: .current) } }
            }, canClear: false)
        if !event.isAllDay {
            time("Starts", Binding { event.start } set: { start in change(event) { $0.move(to: start) } })
            time("Ends", Binding { event.end } set: { end in change(event) { $0.setTimeOfEnd(end, in: .current) } })
        }
        Button {
            change(event) { $0.setAllDay(!event.isAllDay, in: .current) }
        } label: {
            if event.isAllDay { AppIcon("checkmark") }
            Text("All day")
        }
        .accessibilityAddTraits(event.isAllDay ? .isSelected : [])
        let calendar = found.choices.calendars.first { $0.id == event.calendarID }
        menu(calendar?.title ?? "Default calendar", systemImage: "tray", help: "Calendar") {
            Picker("Calendar", selection: Binding { event.calendarID } set: { id in
                change(event) { $0.calendarID = id }
            }) {
                Text("Default calendar").tag(String?.none)
                ForEach(found.choices.calendars) { Text($0.title).tag(Optional($0.id)) }
            }
        }
    }

    private func change(_ event: CreateEvent, _ apply: (inout CreateEvent) -> Void) {
        var event = event
        apply(&event)
        found.draft = .createEvent(event)
    }

    private func time(_ name: String, _ date: Binding<Date>) -> some View {
        DatePicker(name, selection: date, displayedComponents: .hourAndMinute)
            .labelsHidden()
            .controlSize(.small)
            .help(name)
    }

    // MARK: Parts

    private func menu(
        _ title: String, systemImage: String, help: String, @ViewBuilder content: () -> some View
    ) -> some View {
        Menu {
            content().pickerStyle(.inline).labelsHidden()
        } label: {
            AppIcon(systemImage)
            Text(title)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(help)
    }

    #if os(macOS)
    private static let saveTitle = "Save ↩"
    #else
    private static let saveTitle = "Save"
    #endif
}

/// A chip with a day that is chosen in a calendar.
private struct DayChip: View {
    let name: String
    let systemImage: String
    @Binding var day: Day?
    var prefix = ""
    var canClear = true
    @State private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: {
            AppIcon(systemImage)
            Text(day.map { prefix + RelativeDays.current().short($0) } ?? name)
        }
        .help(name)
        .accessibilityLabel(name)
        .accessibilityValue(day.map { RelativeDays.current().short($0) } ?? "None")
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: Spacing.small) {
                DatePicker(
                    name,
                    selection: Binding {
                        (day ?? Day(containing: .now, in: .current)).start(in: .current)
                    } set: { date in
                        day = Day(containing: date, in: .current)
                        isOpen = false
                    }, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                if canClear, day != nil {
                    Button("Clear") {
                        day = nil
                        isOpen = false
                    }
                    .buttonStyle(ChipButtonStyle())
                }
            }
            .padding(Spacing.medium)
            .presentationCompactAdaptation(.popover)
        }
    }
}
