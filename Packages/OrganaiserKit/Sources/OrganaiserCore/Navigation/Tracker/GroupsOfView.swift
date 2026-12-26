/// The rows of a list or board for the highlight and the selection, with the groups they were made from.
struct GroupsOfView {
    let groups: [TaskGroup]
    let lanes: [TaskGroup]
    let rows: [TaskGroupRows]

    init(_ groups: [TaskGroup], _ lanes: [TaskGroup]) {
        self.groups = groups
        self.lanes = lanes
        rows = groups.flatMap { group in
            group.parts.map { part in
                TaskGroupRows(
                    id: part.id, column: group.id, lane: lanes.firstIndex { $0.id == part.subgroup?.id } ?? 0,
                    tasks: part.tasks.map(\.id))
            }
        }
    }
}
