import Foundation

/// Descriptions the epic and milestone commands share.
enum EpicArguments {
    static let epic = "The epic: its name (any case) or its id, as list_epics returns it."
    static let projectKey = """
        The Project key (any case) of the epic's Project; needed only when epics of several Projects have the name.
        """
    static let milestone = "The milestone: its name (any case) or its id, as list_epics returns it."
    static let epicOfMilestone = """
        The name or id of the milestone's epic; needed only when milestones of several epics have the name.
        """
    static let position = "The 0-based place it takes among the others (0 is first)."
}

extension TrackerState {
    // MARK: Finding

    /// The epic a command changes or reads: by name among those of the Project (nil: of all Projects), or by id.
    /// The epics of a Project in Trash cannot be changed.
    func epic(_ reference: String, projectKey: String?) throws(CommandError) -> Epic {
        let project = try projectKey.map { key throws(CommandError) in try requireProject(withKey: key) }
        let candidates = project.map { epics(of: $0.id) } ?? orderedProjects.flatMap { epics(of: $0.id) }
        if let named = try epic(named: reference, among: candidates, field: "epic") { return named }
        guard let epic = UUID(uuidString: reference.trimmed).flatMap({ epics[$0] }) else {
            throw .validation(field: "epic", message: """
                There is no epic “\(reference.trimmed)”\(project.map { " in Project \($0.key)" } ?? "")\
                .\(Self.list(candidates.map(\.name), "epics"))
                """)
        }
        if let project = trashedProject(epic.projectID) { throw .inTrash("Project \(project.key) “\(project.name)”") }
        return epic
    }

    /// The epic with this name; nil when none has it, an error when several do.
    func epic(named name: String, among candidates: [Epic], field: String) throws(CommandError) -> Epic? {
        let named = candidates.filter { $0.name.isSameName(as: name) }
        guard named.count > 1 else { return named.first }
        let places = named.map { "Project \(projects[$0.projectID]?.key ?? "") (\($0.id.uuidString))" }
        throw .validation(field: field, message: """
            Several epics are named “\(named[0].name)”: \(places.joined(separator: ", ")). Give the id instead.
            """)
    }

    /// The milestone a command changes: by name in the epic (nil: in all epics of the Project, or of all), or by id.
    func milestone(
        _ reference: String, epic: String?, projectKey: String?
    ) throws(CommandError) -> Milestone {
        let owners: [Epic]
        if let epic {
            owners = [try self.epic(epic, projectKey: projectKey)]
        } else if let projectKey {
            owners = epics(of: try requireProject(withKey: projectKey).id)
        } else {
            owners = orderedProjects.flatMap { epics(of: $0.id) }
        }
        if let named = try milestone(named: reference, in: owners, field: "milestone") { return named }
        guard let milestone = UUID(uuidString: reference.trimmed).flatMap({ milestones[$0] }),
              let owner = epics[milestone.epicID]
        else {
            throw .validation(field: "milestone", message: noMilestone(reference, in: owners))
        }
        if let project = trashedProject(owner.projectID) { throw .inTrash("Project \(project.key) “\(project.name)”") }
        return milestone
    }

    /// The milestone with this name; nil when none has it, an error when several do.
    func milestone(named name: String, in epics: [Epic], field: String) throws(CommandError) -> Milestone? {
        let named = epics.flatMap { milestones(of: $0.id) }.filter { $0.name.isSameName(as: name) }
        guard named.count > 1 else { return named.first }
        let places = named.map { "“\(self.epics[$0.epicID]?.name ?? "")” (\($0.id.uuidString))" }
        throw .validation(field: field, message: """
            Several milestones are named “\(named[0].name)”: \(places.joined(separator: ", ")). Give the epic or the id.
            """)
    }

    /// "There is no milestone “RC” in the epic “Launch”. The milestones are …"
    func noMilestone(_ reference: String, in epics: [Epic]) -> String {
        let place = epics.count == 1 ? " in the epic “\(epics[0].name)”" : ""
        let names = epics.flatMap { milestones(of: $0.id) }.map(\.name)
        return "There is no milestone “\(reference.trimmed)”\(place).\(Self.list(names, "milestones"))"
    }

    static func list(_ names: [String], _ what: String) -> String {
        names.isEmpty ? "" : " The \(what) are " + names.map { "“\($0)”" }.joined(separator: ", ") + "."
    }

    // MARK: Checking

    /// `name` trimmed, or an error when it is empty or another epic of the Project has it.
    func validEpicName(
        _ name: String, in projectID: Project.ID, excluding: Epic.ID? = nil
    ) throws(CommandError) -> String {
        guard !name.trimmed.isEmpty else { throw .validation(field: "name", message: "An epic needs a name.") }
        let taken = epics(of: projectID).first { $0.id != excluding && $0.name.isSameName(as: name) }
        guard let taken else { return name.trimmed }
        throw .validation(field: "name", message: """
            There is already an epic named “\(taken.name)” in Project \(projects[projectID]?.key ?? "").
            """)
    }

    /// `name` trimmed, or an error when it is empty or another milestone of the epic has it.
    func validMilestoneName(
        _ name: String, in epic: Epic, excluding: Milestone.ID? = nil
    ) throws(CommandError) -> String {
        guard !name.trimmed.isEmpty else { throw .validation(field: "name", message: "A milestone needs a name.") }
        let taken = milestones(of: epic.id).first { $0.id != excluding && $0.name.isSameName(as: name) }
        guard let taken else { return name.trimmed }
        throw .validation(
            field: "name", message: "There is already a milestone named “\(taken.name)” in the epic “\(epic.name)”.")
    }

    /// `position` when it is one among `count` others.
    static func validPosition(_ position: Int, among count: Int) throws(CommandError) -> Int {
        guard (0...count).contains(position) else {
            throw .validation(field: "position", message: "Use a position from 0 to \(count).")
        }
        return position
    }
}

extension CommandContext {
    var today: Day { Day(containing: now, in: timeZone) }

    /// Adds a milestone at the end of the epic.
    mutating func addMilestone(_ new: NewMilestone, to epic: Epic) throws(CommandError) -> Milestone {
        let id = newID()
        let others = state.milestones(of: epic.id)
        let milestone = Milestone(
            id: id, name: try state.validMilestoneName(new.name, in: epic), epicID: epic.id,
            description: new.description?.nonEmpty, day: try TaskFields.valid(new.day, "day"),
            manualOrder: OrderText.place(id, at: others.count, among: others, now: now), createdAt: now)
        state.milestones[id] = milestone
        return milestone
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The trimmed text; nil when nothing is left.
    var nonEmpty: String? { trimmed.isEmpty ? nil : trimmed }

    /// Whether both are the same name, whatever the case and the spaces around them.
    func isSameName(as other: String) -> Bool { trimmed.lowercased() == other.trimmed.lowercased() }
}
