/// A place on the screen with rows of its own: a section of the list or a column of the board or, when the groups
/// are divided again, one part of it, such as where a column and a swimlane meet.
public struct GroupPart: Hashable, Sendable, Identifiable {
    /// The section or column.
    public let group: TaskGroup
    /// The part of it; nil when the groups are not divided.
    public let subgroup: TaskGroup?

    public init(_ group: TaskGroup, _ subgroup: TaskGroup? = nil) {
        self.group = group
        self.subgroup = subgroup
    }

    /// Unique on the screen; the id of the group itself when that is not divided.
    public var id: String { subgroup.map { "\(group.id)/\($0.id)" } ?? group.id }
    public var tasks: [Task] { subgroup?.tasks ?? group.tasks }

    /// What puts a Task here; nil when that is not one value for each grouping, as in the Today list.
    func values(projects: [Project]) -> GroupValues? {
        guard let own = group.values(projects: projects) else { return nil }
        guard let subgroup else { return own }
        return subgroup.values(projects: projects).map {
            GroupValues(fields: own.fields.merging($0.fields), clear: own.clear + $0.clear)
        }
    }

    /// What a new Task gets to appear here; nil when it cannot get here.
    func newTaskFields(projects: [Project], today: Day) -> TaskFields? {
        guard let own = group.newTaskFields(projects: projects, today: today) else { return nil }
        guard let subgroup else { return own }
        return subgroup.newTaskFields(projects: projects, today: today).map(own.merging)
    }
}

extension TaskGroup {
    /// Whether the group says something about its Tasks. The one group of a view without grouping does not.
    public var hasHeader: Bool { property != nil }

    /// The parts that have Tasks, or the whole group when it is not divided.
    public var parts: [GroupPart] {
        subgroups.map { $0.filter { !$0.tasks.isEmpty }.map { GroupPart(self, $0) } } ?? [GroupPart(self)]
    }

    /// The part of this column in a swimlane, also when it has no Tasks.
    public func part(in lane: TaskGroup) -> GroupPart {
        if let subgroup = subgroups?.first(where: { $0.id == lane.id }) { return GroupPart(self, subgroup) }
        return GroupPart(self, TaskGroup(
            property: lane.property, value: lane.value, name: lane.name, count: 0, points: nil, hiddenClosedCount: 0,
            tasks: [], subgroups: nil))
    }
}

extension TaskFields {
    /// These fields and those only `other` has; labels to add add up.
    func merging(_ other: TaskFields) -> TaskFields {
        var result = self
        result.projectKey = projectKey ?? other.projectKey
        result.status = status ?? other.status
        result.category = category ?? other.category
        result.priority = priority ?? other.priority
        result.deadline = deadline ?? other.deadline
        result.plannedDate = plannedDate ?? other.plannedDate
        result.agent = agent ?? other.agent
        result.epic = epic ?? other.epic
        result.milestone = milestone ?? other.milestone
        result.sprint = sprint ?? other.sprint
        result.parent = parent ?? other.parent
        result.addLabels = addLabels.map { $0 + (other.addLabels ?? []) } ?? other.addLabels
        return result
    }
}
