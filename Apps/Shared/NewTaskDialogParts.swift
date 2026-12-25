import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The top line: the Project, the Task it becomes a subtask of, and the way out.
struct NewTaskHeader: View {
    let model: NewTaskModel

    var body: some View {
        HStack(spacing: Spacing.medium) {
            NewTaskMenuButton(property: .project, model: model) {
                TrackerActionLabel(
                    model.values?.project?.name ?? "No Project",
                    icon: TaskPropertyIcon(.project(model.values?.project)))
            }
            if let parent = model.form?.parent {
                Text("Subtask of \(parent.key.description) \(parent.title)")
                    .font(TrackerMetrics.current.valueFont.font)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
                    .lineLimit(1)
            }
            Spacer(minLength: Spacing.medium)
            Button { model.escape() } label: { TaskPropertyIconView(.symbol("xmark")) }
                .buttonStyle(TrackerButtonStyle())
                .accessibilityLabel("Close")
                .help("Close (Esc)")
                #if !os(macOS)
                .keyboardShortcut(.cancelAction)
                #endif
        }
        .padding(.leading, NewTaskDialog.inset)
        .padding(.trailing, Spacing.medium)
        .padding(.top, Spacing.large)
    }
}

/// Title, description and subtasks.
struct NewTaskTexts: View {
    @Bindable var model: NewTaskModel
    let focus: FocusState<NewTaskFocus?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            TextField(
                "Task title", text: title,
                prompt: Text("Task title").foregroundStyle(ColorRole.trackerTextSecondary.color), axis: .vertical
            )
                .textFieldStyle(.plain)
                .font(FontSpec(textStyle: .title2, weight: .semibold).font)
                .foregroundStyle(ColorRole.text.color)
                .focused(focus, equals: .title)
                .onSubmit { focus.wrappedValue = .description }
            description
            if !model.subtasks.isEmpty {
                VStack(spacing: 0) {
                    ForEach(model.subtasks) { NewTaskSubtaskRow(subtask: $0, model: model, focus: focus) }
                }
                .padding(.top, Spacing.xSmall)
            }
        }
    }

    /// Return goes on to the description. The iPhone types it into a field of several lines.
    private var title: Binding<String> {
        Binding { model.title } set: { text in
            if text.last?.isNewline == true { focus.wrappedValue = .description }
            model.title = text
        }
    }

    #if os(macOS)
    private var description: some View {
        DescriptionEditor(text: $model.description, focus: focus, field: .description)
            .frame(minHeight: Self.descriptionMinHeight, alignment: .top)
            .contentShape(Rectangle())
            .onTapGesture { focus.wrappedValue = .description }
    }
    #else
    private var description: some View {
        // Laid out like the editor, which gets its height from it.
        Text(model.description.isEmpty ? "Add description…" : model.description + " ")
            .font(TextRole.body.font)
            .lineSpacing(MarkdownStyle.lineSpacing)
            .foregroundStyle(ColorRole.trackerTextSecondary.color)
            .opacity(model.description.isEmpty ? 1 : 0)
            .accessibilityHidden(true)
            .frame(maxWidth: .infinity, minHeight: Self.descriptionMinHeight, alignment: .topLeading)
            .background {
                TextEditor(text: $model.description)
                    .font(TextRole.body.font)
                    .lineSpacing(MarkdownStyle.lineSpacing)
                    .foregroundStyle(ColorRole.text.color)
                    .scrollContentBackground(.hidden)
                    .scrollDisabled(true)
                    .padding(.horizontal, -Self.editorInset)
                    .padding(.vertical, -Self.editorTopInset)
                    .focused(focus, equals: .description)
                    .accessibilityLabel("Description")
            }
    }

    /// The room the text view keeps beside its text.
    private static let editorInset: CGFloat = 5
    /// And above it.
    private static let editorTopInset: CGFloat = 8
    #endif

    private static let descriptionMinHeight: CGFloat = 60
}

/// A subtask to create with the Task. A list pasted into it becomes one subtask per line.
private struct NewTaskSubtaskRow: View {
    let subtask: NewTaskModel.Subtask
    let model: NewTaskModel
    let focus: FocusState<NewTaskFocus?>.Binding
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: TrackerMetrics.current.iconSpacing) {
            TaskPropertyIconView(.status(StatusMark(.backlog)))
            TextField("Subtask title", text: title, axis: .vertical)
                .textFieldStyle(.plain)
                .font(TrackerMetrics.current.titleFont.font)
                .foregroundStyle(ColorRole.text.color)
                .focused(focus, equals: .subtask(subtask.id))
                .onSubmit { focus.wrappedValue = .subtask(model.addSubtask(below: subtask.id)) }
                .onKeyPress(.delete) { subtask.title.isEmpty ? remove() : .ignored }
            if subtask.subtaskCount > 0 {
                Text(subtask.subtaskCount == 1 ? "1 subtask" : "\(subtask.subtaskCount) subtasks")
                    .font(TrackerMetrics.current.valueFont.font)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
            }
            Button { _ = remove() } label: { TaskPropertyIconView(.symbol("xmark")) }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove subtask")
                #if os(macOS)
                .showsOnHover(isHovered)
                #endif
        }
        .frame(minHeight: TrackerMetrics.current.minimumTarget)
        .padding(.vertical, Spacing.tiny)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }

    private var title: Binding<String> {
        Binding { subtask.title } set: { text in
            guard text != subtask.title, let next = model.edit(subtask.id, title: text) else { return }
            focus.wrappedValue = .subtask(next)
        }
    }

    private func remove() -> KeyPress.Result {
        let above = model.removeSubtask(subtask.id)
        focus.wrappedValue = above.map { .subtask($0) } ?? .description
        return .handled
    }
}

/// The properties in one row: the value of a set one, the icon of the others.
struct NewTaskProperties: View {
    let model: NewTaskModel
    /// Whether the row has the focus, so that each property shows the key that opens it.
    let showsKeys: Bool

    var body: some View {
        WrappingLayout(spacing: Spacing.small) {
            ForEach(model.properties) { property in
                NewTaskMenuButton(property: property, model: model) {
                    HStack(spacing: TrackerMetrics.current.iconSpacing) {
                        if let content = content(of: property) {
                            TaskPropertyLabel(content)
                        } else {
                            TaskPropertyIconView(TaskPropertyIcon(property))
                        }
                        if showsKeys, let keys = NewTaskModel.readableKeys(of: property) {
                            Text(keys)
                                .font(TrackerMetrics.current.keyFont.font)
                                .foregroundStyle(ColorRole.trackerTextSecondary.color)
                                .accessibilityHidden(true)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: TrackerMetrics.current.minimumTarget, alignment: .leading)
    }

    private func content(of property: EditableProperty) -> TaskPropertyContent? {
        model.values.flatMap {
            TaskPropertyContent(property, of: $0, in: model.form?.statuses ?? [], on: .current())
        }
    }
}

/// A button that opens the menu of a property.
private struct NewTaskMenuButton<Label: View>: View {
    let property: EditableProperty
    let model: NewTaskModel
    @ViewBuilder let label: Label

    private var isOpen: Binding<Bool> {
        Binding { model.openMenu == property } set: { isPresented in
            if !isPresented, model.openMenu == property { model.openMenu = nil }
        }
    }

    var body: some View {
        Button { model.openMenu = property } label: { label }
            .buttonStyle(TrackerChipStyle(isOpen: isOpen.wrappedValue))
            .help(help)
            .accessibilityLabel(property.name)
            .accessibilityValue(value)
            .popover(isPresented: isOpen, arrowEdge: .bottom) {
                if let content = model.menuContent {
                    PropertyMenu(content) { choice in
                        _Concurrency.Task { await model.choose(choice) }
                    }
                    .presentationCompactAdaptation(.popover)
                }
            }
    }

    private var value: String {
        guard let values = model.values, property.isSet(in: values),
              let content = TaskPropertyContent(property, of: values, in: [], on: .current()) else { return "Not set" }
        return String(content.spoken.dropFirst(property.name.count + 2))
    }

    /// The name and the key, with and without the focus in a text.
    private var help: String {
        guard let keys = NewTaskModel.readableKeys(of: property) else { return property.name }
        guard let whileTyping = NewTaskModel.readableKeys(of: property, isEditingText: true) else {
            return "\(property.name) (\(keys), outside the texts)"
        }
        return keys == whileTyping
            ? "\(property.name) (\(keys))" : "\(property.name) (\(keys), while typing \(whileTyping))"
    }
}

/// What the user should know before creating: text from earlier, what was left out, and why the last step failed.
struct NewTaskMessages: View {
    let model: NewTaskModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            if model.isRestored {
                HStack(spacing: Spacing.small) {
                    Text("You had not finished this Task.")
                    Button("Start Over") { _Concurrency.Task { await model.startOver() } }
                        .buttonStyle(.plain)
                        .foregroundStyle(.tint)
                }
            }
            if !model.leftOut.isEmpty {
                Text("Left out, because it is gone or of another Project: \(model.leftOut.joined(separator: ", "))")
            }
            if let message = model.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(ColorRole.danger.color)
            }
        }
        .font(TextRole.callout.font)
        .foregroundStyle(ColorRole.trackerTextSecondary.color)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, NewTaskDialog.inset)
        .padding(.bottom, hasMessages ? Spacing.large : 0)
    }

    private var hasMessages: Bool {
        model.isRestored || !model.leftOut.isEmpty || model.errorMessage != nil
    }
}

/// The bottom line: a new subtask, "Create more" and "Create", or the question what to do with the text.
struct NewTaskFooter: View {
    @Bindable var model: NewTaskModel
    let addSubtask: () -> Void

    var body: some View {
        Group {
            if model.isAskingToSaveDraft {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Spacing.medium) {
                        question
                        Spacer(minLength: Spacing.large)
                        answers
                    }
                    VStack(alignment: .leading, spacing: Spacing.large) {
                        question
                        HStack(spacing: Spacing.medium) { answers }
                    }
                }
            } else {
                actions
            }
        }
        .padding(.horizontal, NewTaskDialog.inset)
        .padding(.vertical, Spacing.large)
        .frame(minHeight: Self.minHeight)
    }

    /// The same for both, so that the dialog does not jump.
    private static let minHeight: CGFloat = 52

    private var question: some View {
        Text("Save this Task as a draft?")
            .font(TrackerMetrics.current.headerFont.font)
            .foregroundStyle(ColorRole.text.color)
            .lineLimit(1)
            .fixedSize()
    }

    @ViewBuilder private var answers: some View {
        Button("Discard", role: .destructive) { model.discard() }
            .keyboardShortcut(.delete, modifiers: .command)
            .help("Forget the text (⌘⌫)")
            .panelButton()
        Button("Keep Writing") { model.keepWriting() }
            #if !os(macOS)
            .keyboardShortcut(.cancelAction)
            #endif
            .help("Go back to the Task (Esc)")
            .panelButton()
        Button("Save Draft") { _Concurrency.Task { await model.saveDraft() } }
            .panelButton(isMain: true)
            .keyboardShortcut(.defaultAction)
            .help("Finish it later, on any of your devices (↩)")
    }

    private var actions: some View {
        HStack(spacing: Spacing.large) {
            Button(action: addSubtask) { TaskPropertyIconView(.symbol("list.bullet.indent")) }
                .buttonStyle(TrackerButtonStyle())
                .keyboardShortcut(.addSubtask)
                .accessibilityLabel("Add subtask")
                .help("Add a subtask, or paste a list (\(AppAction.addSubtask.readableKeys[0]))")
                .padding(.leading, -Spacing.medium)
            if model.createsMore, let created = model.createdTask {
                Text("Created \(created.key.description)")
                    .font(TrackerMetrics.current.valueFont.font)
                    .monospacedDigit()
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
            }
            Spacer(minLength: 0)
            Toggle("Create more", isOn: $model.createsMore)
                #if os(macOS)
                .toggleStyle(PageToggleStyle(spacing: Spacing.medium))
                #else
                .toggleStyle(.switch)
                .controlSize(.mini)
                #endif
                .font(TrackerMetrics.current.valueFont.font)
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
                .fixedSize()
            Button("Create") { _Concurrency.Task { await model.create() } }
                .panelButton(isMain: true)
                .keyboardShortcut(.createTask)
                .disabled(!model.canCreate)
                .help("Create the Task (\(AppAction.createTask.readableKeys[0]))")
        }
    }
}
