import Foundation

extension TrackerState {
    /// The Status with `id`, or a validation error on `field` that tells how to find a valid one.
    private func status(withID id: Status.ID, field: String) throws(CommandError) -> Status {
        guard let status = statuses[id] else {
            throw .validation(
                field: field,
                message: "There is no Status with the id \(id.uuidString). List the Statuses to see their ids."
            )
        }
        return status
    }

    /// The Status with `id` for a command that changes it. The set of a Project in Trash cannot be changed.
    func statusToChange(withID id: Status.ID) throws(CommandError) -> Status {
        let status = try status(withID: id, field: "statusID")
        guard !status.isDuplicate else {
            throw .validation(field: "statusID", message: """
                “\(status.name)” is a reserved Status: it cannot be renamed, moved, recategorized or deleted.
                """)
        }
        if let project = trashedProject(status.projectID) { throw .inTrash("Project \(project.key) “\(project.name)”") }
        return status
    }

    /// The Status with `id` for a Task of the Project (nil: without a Project): one of another set is an error.
    func status(
        withID id: Status.ID, forTaskIn projectID: Project.ID?, field: String = "statusID"
    ) throws(CommandError) -> Status {
        let status = try status(withID: id, field: field)
        guard status.projectID != projectID else { return status }
        let list = if let key = projectID.flatMap({ projects[$0]?.key }) {
            "Project \(key) has its own Statuses: list them with list_statuses and projectKey \(key)."
        } else {
            "Tasks without a Project have their own Statuses: list them with list_statuses without a projectKey."
        }
        throw .validation(field: field, message: "“\(status.name)” belongs to another set of Statuses. \(list)")
    }

    /// The id of the Project whose set a Status command acts on; nil for the set of Tasks without a Project.
    func statusSet(ofProjectWithKey key: String?) throws(CommandError) -> Project.ID? {
        guard let key else { return nil }
        return try requireProject(withKey: key).id
    }

    /// `name` trimmed, or a validation error when it is empty or another Status of the set already has it
    /// (case-insensitive). `excluding` is the Status being renamed.
    func validatedStatusName(
        _ name: String, in projectID: Project.ID?, excluding: Status.ID? = nil
    ) throws(CommandError) -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw .validation(field: "name", message: "A Status needs a name.") }
        guard !Status.isDuplicateName(name) else {
            throw .validation(field: "name", message: "The Status name “\(Status.duplicateName)” is reserved.")
        }
        let taken = statuses(of: projectID).contains {
            $0.id != excluding && $0.name.caseInsensitiveCompare(name) == .orderedSame
        }
        guard !taken else {
            throw .validation(field: "name", message: "There is already a Status named “\(name)” in this set.")
        }
        return name
    }

    /// Statuses that are not in `earlier` (undo brings them back) get the first free name when another Status of their
    /// set has theirs by now, or when it is reserved. It depends on the Statuses only, so two devices with the same
    /// ones choose the same name.
    mutating func giveFreeNamesToReturnedStatuses(since earlier: TrackerState) {
        let returned = statuses.values.filter { earlier.statuses[$0.id] == nil && !$0.isDuplicate }
        for status in returned.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            let others = statuses(of: status.projectID).filter { $0.id != status.id }
            // Statuses that come back together, with their Project, keep the names they had.
            let taken = others.filter { earlier.statuses[$0.id] != nil }.map(\.name) + [Status.duplicateName]
            guard Status.freeName(like: status.name, besides: taken) != status.name else { continue }
            statuses[status.id]?.name = Status.freeName(
                like: status.name, besides: others.map(\.name) + [Status.duplicateName])
        }
    }

    /// Why a Status that has another name than in `earlier` cannot have it, or nil. Two with the same name that sync
    /// brought do not count. Worded like `ruleViolation`.
    func takenStatusNameProblem(since earlier: TrackerState) -> String? {
        let renamed = statuses.values.filter { status in
            earlier.statuses[status.id].map { $0.name != status.name } ?? false
        }
        let taken = renamed.compactMap { status in
            statuses(of: status.projectID).first {
                $0.id != status.id && $0.name.caseInsensitiveCompare(status.name) == .orderedSame
            }?.name
        }
        return taken.min().map { "there is already a Status named “\($0)” in this set." }
    }

    /// The first other Status of the same set and category, or an error when `status` is the only one there.
    func otherStatus(inCategoryOf status: Status) throws(CommandError) -> Status {
        let siblings = statuses(in: status.category, of: status.projectID)
        guard let other = siblings.first(where: { $0.id != status.id }) else {
            throw .onlyStatusInCategory(name: status.name, category: status.category)
        }
        return other
    }

    static func checkStatusPosition(_ position: Int, in allowed: ClosedRange<Int>) throws(CommandError) {
        guard !allowed.contains(position) else { return }
        throw .validation(
            field: "position",
            message: allowed.upperBound == 0
                ? "The Status is the only one in its category, so its position is 0."
                : "Use a position from 0 to \(allowed.upperBound): the place within the category of the Status."
        )
    }

    /// Stores `ordered`, the Statuses of one category of one set, as their order, renumbering positions 0, 1, 2 …
    /// Only Statuses whose position changes are touched, and nothing when they already are in this order.
    mutating func setStatusOrder(_ ordered: [Status]) {
        guard let first = ordered.first,
              statuses(in: first.category, of: first.projectID).map(\.id) != ordered.map(\.id) else { return }
        for (position, status) in ordered.enumerated() where status.position != position {
            statuses[status.id]?.position = position
        }
    }
}
