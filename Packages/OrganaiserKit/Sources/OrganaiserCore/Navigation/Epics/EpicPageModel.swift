import Foundation
import Observation

/// One epic opened as a page and edited in place, without any UI: shared by Mac and iPhone. As on the page of a Task
/// there is no Save: a text is saved when its field is left, everything else at once. Its Tasks show in the groups of
/// its milestones.
@MainActor
@Observable
public final class EpicPageModel: SavesTypedTexts {
    public enum State: Hashable, Sendable {
        case loading
        case shown
        /// The epic was deleted, or its Project is in Trash.
        case gone
    }

    public let epicID: Epic.ID
    public let commands: CommandLayer

    public private(set) var state: State = .loading
    /// The epic as stored, with its milestones in order and its progress; the last known one when it is gone.
    public private(set) var details: EpicDetails?
    public private(set) var project: Project?
    /// The Tasks of the epic, closed ones too, in a group for each milestone and one for those without.
    public private(set) var tasks: ViewResult?
    public var name = TextDraft()
    public var description = TextDraft()
    /// The names and the descriptions of the milestones as they stand in their fields.
    public var milestoneNames = TextDrafts<Milestone.ID>()
    public var milestoneDescriptions = TextDrafts<Milestone.ID>(allowsEmpty: true)
    /// The name of the milestone being added.
    public var newMilestone = "" {
        didSet { if newMilestone != oldValue { keepNewMilestone() } }
    }
    /// Why the last change was not saved, in user-facing English.
    public var errorMessage: String?

    /// Counts loads and saves; a load that is no longer the latest is dropped.
    @ObservationIgnored private var revision = 0

    @ObservationIgnored private let drafts: any CommentDraftStore
    @ObservationIgnored private var hasRestoredTexts = false
    /// Whether this device keeps the new milestone: from the first time the user left the app in the middle of it.
    /// Closing the page adds it, so there is nothing to keep before.
    @ObservationIgnored private var keepsNewMilestone = false

    /// - Parameter drafts: where this device keeps a new milestone that is half typed.
    public init(commands: CommandLayer, epicID: Epic.ID, drafts: any CommentDraftStore = InMemoryCommentDraftStore()) {
        self.commands = commands
        self.epicID = epicID
        self.drafts = drafts
    }

    private var reference: String { epicID.uuidString }

    // MARK: What is shown

    /// A milestone with its Tasks; `milestone` is nil for the Tasks of the epic without one.
    public struct Stage: Identifiable, Hashable, Sendable {
        public var milestone: MilestoneDetails?
        public var tasks: [Task]

        public var id: String { milestone?.id.uuidString ?? "" }
    }

    /// The milestones in order with their Tasks, then the Tasks without a milestone, if there are any.
    public var stages: [Stage] {
        guard let details else { return [] }
        let groups = self.tasks?.groups ?? []
        func tasks(_ milestone: Milestone.ID?) -> [Task] {
            groups.first { $0.value == milestone?.uuidString }?.tasks ?? []
        }
        let rest = tasks(nil)
        return details.milestones.map { Stage(milestone: $0, tasks: tasks($0.id)) }
            + (rest.isEmpty ? [] : [Stage(milestone: nil, tasks: rest)])
    }

    /// What a new Task gets to be in the epic, and in the milestone if there is one: for the new-Task dialog.
    public func newTaskFields(in milestone: Milestone.ID? = nil) -> TaskFields {
        TaskFields(projectKey: project?.key, epic: reference, milestone: milestone?.uuidString)
    }

    // MARK: Loading

    public func refresh() async {
        revision += 1
        let revision = revision
        do {
            let details = try await commands.execute(GetEpic(epic: reference), as: .user)
            let project = try await commands.execute(ListProjects(), as: .user)
                .first { $0.id == details.epic.projectID }
            let tasks = try await commands.execute(
                ListTasks(ViewQuery(filter: .epic(reference), grouping: .milestone, closed: .all)), as: .user)
            guard revision == self.revision else { return }
            (self.details, self.project, self.tasks, state) = (details, project, tasks, .shown)
            name.receive(details.epic.name)
            description.receive(details.epic.description ?? "")
            let milestones = details.milestones.map(\.milestone)
            milestoneNames.receive(milestones.map { ($0.id, $0.name) })
            milestoneDescriptions.receive(milestones.map { ($0.id, $0.description ?? "") })
            restoreNewMilestone()
        } catch {
            guard revision == self.revision else { return }
            switch error {
            case .inTrash, .notFound, .validation: state = .gone
            default: errorMessage = error.localizedDescription
            }
        }
    }

    /// Refreshes whenever the Tracker data changes, also by sync, until the calling task is cancelled.
    public func follow() async {
        let updates = await commands.updates()
        await refresh()  // Whatever changed before the subscription.
        for await _ in updates { await refresh() }
    }

    /// Takes up the new milestone that was being typed when the app ended, once.
    private func restoreNewMilestone() {
        guard !hasRestoredTexts else { return }
        hasRestoredTexts = true
        guard let text = drafts.load(of: epicID).newMilestone else { return }
        keepsNewMilestone = true
        if newMilestone.isEmpty { newMilestone = text }
    }

    private func keepNewMilestone() {
        guard hasRestoredTexts, keepsNewMilestone else { return }
        var texts = CommentDrafts()
        if !newMilestone.isEmpty { texts.newMilestone = newMilestone }
        drafts.save(texts, of: epicID)
    }

    // MARK: The epic

    /// Saves the name; an empty one is taken back.
    public func saveName() async {
        guard name.hasChanges else { return }
        let new = name.text.trimmed
        guard !new.isEmpty, new != name.stored else {
            name.takeStored()
            return
        }
        let before = name.stored
        name.saving(new)
        await run(EditEpic(epic: reference, name: new)) { name.savingFailed(stored: before) }
    }

    public func saveDescription() async {
        guard description.hasChanges else { return }
        let before = description.stored
        description.saving(description.text)
        await run(EditEpic(epic: reference, description: description.text)) {
            description.savingFailed(stored: before)
        }
    }

    public func saveChangedTexts() async {
        keepsNewMilestone = true
        keepNewMilestone()
        await saveName()
        await saveDescription()
        for milestone in details?.milestones ?? [] {
            await saveName(of: milestone.id)
            await saveDescription(of: milestone.id)
        }
    }

    public func saveTexts() async {
        await saveChangedTexts()
        await addMilestone()
    }

    public var unsavedCommands: [any Command] {
        let new = name.text.trimmed
        let name = name.hasChanges && !new.isEmpty ? new : nil
        let description = description.hasChanges ? description.text : nil
        let hasTexts = name != nil || description != nil
        let texts = hasTexts ? [EditEpic(epic: reference, name: name, description: description)] : []
        let names: [any Command] = (details?.milestones ?? []).compactMap { milestone in
            milestoneNames.change(of: milestone.id).map {
                EditMilestone(milestone: milestone.id.uuidString, name: $0)
            }
        }
        let descriptions: [any Command] = (details?.milestones ?? []).compactMap { milestone in
            milestoneDescriptions.change(of: milestone.id).map {
                EditMilestone(milestone: milestone.id.uuidString, description: $0)
            }
        }
        let added = newMilestone.trimmed.isEmpty ? [] : [CreateMilestone(epic: reference, name: newMilestone)]
        return texts + names + descriptions + added
    }

    /// An epic without a start day gets today when it goes In Progress.
    public func set(state: EpicState) async {
        guard state != details?.epic.state else { return }
        await run(EditEpic(epic: reference, state: state))
    }

    public func set(priority: Priority?) async {
        guard priority != details?.epic.priority else { return }
        await run(EditEpic(epic: reference, priority: priority, clear: priority == nil ? [.priority] : nil))
    }

    public func set(startDay day: Day?) async {
        guard day != details?.epic.startDay else { return }
        await run(EditEpic(epic: reference, startDay: day, clear: day == nil ? [.startDay] : nil))
    }

    public func set(targetDay day: Day?) async {
        guard day != details?.epic.targetDay else { return }
        await run(EditEpic(epic: reference, targetDay: day, clear: day == nil ? [.targetDay] : nil))
    }

    /// Deletes the epic with its milestones; its Tasks stay. Returns whether it succeeded.
    public func delete() async -> Bool {
        guard await run(DeleteEpic(epic: reference)) else { return false }
        state = .gone
        newMilestone = ""
        return true
    }

    // MARK: Milestones

    /// Adds a milestone with the name in the field, after the others. A refused name stays in the field.
    public func addMilestone() async {
        let name = newMilestone
        guard !name.trimmed.isEmpty else { return }
        newMilestone = ""  // At once: Return and leaving the field can both ask for it.
        await run(CreateMilestone(epic: reference, name: name)) {
            if newMilestone.isEmpty { newMilestone = name }
        }
    }

    /// Saves the name in the field of a milestone. An empty or refused one goes back to the stored one.
    public func saveName(of milestone: Milestone.ID) async {
        guard let (name, before) = milestoneNames.startSaving(milestone) else { return }
        let succeeded = await run(EditMilestone(milestone: milestone.uuidString, name: name))
        milestoneNames.endSaving(milestone, succeeded: succeeded, before: before)
        if !succeeded, milestoneNames[milestone] == name { milestoneNames.takeStored(milestone) }
    }

    /// Saves the description in the field of a milestone; an empty one is removed.
    public func saveDescription(of milestone: Milestone.ID) async {
        guard let (text, before) = milestoneDescriptions.startSaving(milestone) else { return }
        let succeeded = await run(EditMilestone(milestone: milestone.uuidString, description: text))
        milestoneDescriptions.endSaving(milestone, succeeded: succeeded, before: before)
    }

    public func set(day: Day?, of milestone: Milestone.ID) async {
        guard day != self.milestone(milestone)?.day else { return }
        await run(EditMilestone(milestone: milestone.uuidString, day: day, clear: day == nil ? [.day] : nil))
    }

    public func canMove(_ milestone: Milestone.ID, by step: Int) -> Bool {
        place(of: milestone).map { details?.milestones.indices.contains($0 + step) ?? false } ?? false
    }

    /// Moves a milestone up (-1) or down (1).
    public func move(_ milestone: Milestone.ID, by step: Int) async {
        guard canMove(milestone, by: step), let place = place(of: milestone) else { return }
        await run(MoveMilestone(milestone: milestone.uuidString, position: place + step))
    }

    /// Deletes the milestone; its Tasks stay in the epic.
    public func delete(_ milestone: Milestone.ID) async {
        await run(DeleteMilestone(milestone: milestone.uuidString))
    }

    private func milestone(_ id: Milestone.ID) -> Milestone? {
        details?.milestones.first { $0.id == id }?.milestone
    }

    private func place(of milestone: Milestone.ID) -> Int? {
        details?.milestones.firstIndex { $0.id == milestone }
    }

    /// Runs `command` as the user, shows its error if it fails, and loads the epic again. Returns whether it succeeded.
    /// - Parameter failed: runs before the epic is loaded, so that a refused text counts as a change again.
    @discardableResult
    private func run(_ command: some Command, failed: () -> Void = {}) async -> Bool {
        var succeeded = false
        do {
            _ = try await commands.execute(command, as: .user)
            errorMessage = nil
            succeeded = true
        } catch {
            errorMessage = error.localizedDescription
            failed()
        }
        await refresh()
        return succeeded
    }
}
