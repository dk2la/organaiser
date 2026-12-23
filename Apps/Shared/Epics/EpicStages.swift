import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The milestones of an epic in order, each with its Tasks, then the Tasks without one.
struct EpicStages: View {
    @Bindable var model: EpicPageModel
    let focus: FocusState<EpicPageField?>.Binding
    let actions: EpicPageView.Actions
    @State private var isAdding = false

    private let metrics = TrackerMetrics.current

    private var hasMilestones: Bool { model.details?.milestones.isEmpty == false }

    var body: some View {
        let source = rows
        // The Tasks can be many.
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(model.stages.filter { $0.milestone != nil }) { stage in
                if let milestone = stage.milestone {
                    MilestoneHeader(details: milestone, model: model, focus: focus) {
                        actions.newTask(model.newTaskFields(in: milestone.id))
                    }
                }
                tasks(stage.tasks, from: source)
            }
            addMilestone
            let rest = model.stages.first { $0.milestone == nil }?.tasks ?? []
            if !rest.isEmpty || !hasMilestones {
                TrackerGroupHeader(
                    TrackerGroupHeaderContent(name: hasMilestones ? "No milestone" : "Tasks", count: rest.count)
                ) {
                    actions.newTask(model.newTaskFields())
                }
                .padding(.top, Spacing.large)
                tasks(rest, from: source)
            }
        }
    }

    private func tasks(_ tasks: [OrganaiserCore.Task], from source: TaskItemSource?) -> some View {
        ForEach(tasks) { task in
            if let source {
                EpicTaskRow(content: source.content(of: task)) { actions.openTask(task.id) }
            }
        }
    }

    /// The rows look like those of a view; which epic they are in needs no saying here.
    private var rows: TaskItemSource? {
        guard let tasks = model.tasks, let epic = model.details?.epic else { return nil }
        return TaskItemSource(
            tasks, of: .epic(epic.id, project: epic.projectID), settings: .tasksOfEpic, projects: [], on: .current())
    }

    private var addMilestone: some View {
        addMilestoneRow
            // One that was half typed when the app ended is there again.
            .onChange(of: model.newMilestone.isEmpty, initial: true) { _, isEmpty in
                if !isEmpty { isAdding = true }
            }
    }

    @ViewBuilder private var addMilestoneRow: some View {
        if isAdding {
            HStack(spacing: TrackerMetrics.current.iconSpacing) {
                TaskPropertyIconView(.symbol("diamond"))
                TextField("Milestone name", text: $model.newMilestone)
                    .textFieldStyle(.plain)
                    .font(TrackerMetrics.current.headerFont.font)
                    .focused(focus, equals: .newMilestone)
                    // Return adds it and starts the next one.
                    .onSubmit {
                        guard !model.newMilestone.isEmpty else { return stopAdding() }
                        _Concurrency.Task {
                            await model.addMilestone()
                            focus.wrappedValue = .newMilestone
                        }
                    }
                    .onKeyPress(.escape) {
                        model.newMilestone = ""
                        stopAdding()
                        return .handled
                    }
                    .onChange(of: focus.wrappedValue) { old, new in
                        if old == .newMilestone, new != .newMilestone, model.newMilestone.isEmpty { stopAdding() }
                    }
            }
            .padding(.horizontal, TrackerMetrics.current.horizontalPadding)
            .frame(minHeight: max(TrackerMetrics.current.minimumTarget, 32))
            .padding(.top, Spacing.medium)
        } else {
            Button {
                isAdding = true
                _Concurrency.Task { focus.wrappedValue = .newMilestone }  // Once the field is there.
            } label: {
                TrackerActionLabel("Add milestone", icon: .symbol("plus"), color: .trackerTextSecondary)
            }
            .buttonStyle(TrackerButtonStyle())
            .padding(.leading, metrics.horizontalPadding - Spacing.medium)
            .padding(.top, Spacing.medium)
        }
    }

    private func stopAdding() {
        isAdding = false
        if focus.wrappedValue == .newMilestone { focus.wrappedValue = nil }
    }
}

/// A Task on the page of an epic; a click opens it.
private struct EpicTaskRow: View {
    let content: TaskItemContent
    let open: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: open) { TaskRow(content, state: isHovered ? .hovered : []) }
            #if os(macOS)
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            #else
            .buttonStyle(TrackerRowButtonStyle())
            #endif
    }
}

/// A milestone above its Tasks: name, day and progress, a `+` for a new Task and a menu for the rest. The name and the
/// description are edited in place.
private struct MilestoneHeader: View {
    let details: MilestoneDetails
    @Bindable var model: EpicPageModel
    let focus: FocusState<EpicPageField?>.Binding
    let addTask: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var isDescribing = false
    @State private var dayMenu: PropertyMenuModel?
    @State private var isDeleting = false

    private var milestone: Milestone { details.milestone }
    private let metrics = TrackerMetrics.current

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if DesignPlatform.current == .iPhone { day.padding(.leading, metrics.horizontalPadding) }
            if isDescribing || milestone.description != nil { descriptionField }
        }
        .padding(.top, Spacing.medium)
        .onChange(of: focus.wrappedValue) { old, _ in
            guard !scenePhase.isLeavingApp else { return }
            if old == .milestone(milestone.id) { saveName() }
            if old == .milestoneDescription(milestone.id) { saveDescription() }
        }
        .confirmationDialog("Delete “\(milestone.name)”?", isPresented: $isDeleting) {
            Button("Delete Milestone", role: .destructive) {
                _Concurrency.Task { await model.delete(milestone.id) }
            }
        } message: {
            Text("Its Tasks stay in the epic, without a milestone. The Activity log can undo it.")
        }
    }

    private var header: some View {
        HStack(spacing: metrics.iconSpacing) {
            TaskPropertyIconView(.symbol("diamond"))
            TextField("Name", text: $model.milestoneNames[milestone.id])
                .textFieldStyle(.plain)
                .font(metrics.headerFont.font)
                .foregroundStyle(ColorRole.text.color)
                .focused(focus, equals: .milestone(milestone.id))
                .onSubmit { focus.wrappedValue = nil }
                .onKeyPress(.escape) {
                    model.milestoneNames.takeStored(milestone.id)
                    focus.wrappedValue = nil
                    return .handled
                }
            Spacer(minLength: Spacing.medium)
            if DesignPlatform.current == .mac { day }
            if let progress = details.progress.map(ProgressContent.init) {
                HStack(spacing: Spacing.small) {
                    TaskPropertyIconView(.progress(progress.fraction))
                    Text(progress.short)
                        .font(metrics.keyFont.font)
                        .monospacedDigit()
                        .foregroundStyle(ColorRole.trackerTextSecondary.color)
                        .fixedSize()
                }
                .help(progress.spoken)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(progress.spoken)
            }
            HStack(spacing: 0) {
                menu
                Button("New Task in \(milestone.name)", systemImage: "plus", action: addTask)
                    .buttonStyle(TrackerAddButtonStyle())
            }
            .foregroundStyle(ColorRole.trackerTextSecondary.color)
        }
        .padding(.leading, metrics.horizontalPadding)
        .padding(.trailing, Spacing.xSmall)  // As in the header of a group.
        .frame(minHeight: max(metrics.minimumTarget, 32))
        #if os(macOS)
        .background(ColorRole.trackerGroupHeader.color, in: RoundedRectangle(cornerRadius: Radius.control))
        #else
        .background(ColorRole.trackerGroupHeader.color)
        #endif
        .choosesDay(menu: $dayMenu) { await model.set(day: $0, of: milestone.id) }
    }

    /// In the header, or on the iPhone below it, where the header has no room.
    @ViewBuilder private var day: some View {
        if milestone.day != nil {
            DayButton(
                name: "day", icon: "calendar", day: milestone.day, isClosed: isReached, commands: model.commands
            ) {
                await model.set(day: $0, of: milestone.id)
            }
            .font(metrics.valueFont.font)
        }
    }

    /// Whether every Task of the milestone is completed: then a day in the past is no warning.
    private var isReached: Bool { details.progress.map { $0.completed == $0.total } ?? false }

    private var menu: some View {
        Menu("Change \(milestone.name)", systemImage: "ellipsis") {
            Button(milestone.day == nil ? "Set Day…" : "Change Day…") {
                dayMenu = .day(named: "day", commands: model.commands, current: milestone.day)
            }
            if milestone.description == nil {
                Button("Add Description") {
                    isDescribing = true
                    _Concurrency.Task { focus.wrappedValue = .milestoneDescription(milestone.id) }
                }
            }
            Divider()
            Button("Move Up") { _Concurrency.Task { await model.move(milestone.id, by: -1) } }
                .disabled(!model.canMove(milestone.id, by: -1))
            Button("Move Down") { _Concurrency.Task { await model.move(milestone.id, by: 1) } }
                .disabled(!model.canMove(milestone.id, by: 1))
            Divider()
            Button("Delete…", role: .destructive) { isDeleting = true }
        }
        .labelStyle(.iconOnly)
        .menuStyle(.button)
        .buttonStyle(TrackerButtonStyle())
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var descriptionField: some View {
        TextField("Add description…", text: $model.milestoneDescriptions[milestone.id], axis: .vertical)
            .textFieldStyle(.plain)
            .font(TextRole.callout.font)
            .foregroundStyle(ColorRole.trackerTextSecondary.color)
            .focused(focus, equals: .milestoneDescription(milestone.id))
            .startsNewLineOnReturn()
            .onKeyPress(.escape) {
                focus.wrappedValue = nil
                return .handled
            }
            .padding(.horizontal, metrics.horizontalPadding)
            .padding(.vertical, Spacing.small)
    }

    private func saveName() {
        _Concurrency.Task { await model.saveName(of: milestone.id) }
    }

    private func saveDescription() {
        isDescribing = false
        _Concurrency.Task { await model.saveDescription(of: milestone.id) }
    }
}
