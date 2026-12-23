import Foundation
import OrganaiserCore
import Testing

/// Views by parent, and what they say about subtasks.
struct SubtaskViewTests {
    /// ORG-1 “Trip” has ORG-2 “Flights” and ORG-3 “Hotel”, ORG-3 has WORK-1 “Compare”; ORG-4 “Milk” stands alone.
    private func tracker() async throws -> SubtaskBed {
        let bed = try await SubtaskBed()
        try await bed.create(
            .tree("Trip", in: "ORG", .tree("Flights"), .tree("Hotel", .tree("Compare", in: "WORK"))),
            .tree("Milk", in: "ORG"))
        return bed
    }

    private func view(_ bed: SubtaskBed, _ query: ViewQuery) async throws -> ViewResult {
        try await bed.commands.execute(ListTasks(query), as: .user)
    }

    private func titles(_ bed: SubtaskBed, _ condition: TaskCondition) async throws -> [String] {
        try await view(bed, ViewQuery(filter: TaskFilter(conditions: [condition]))).groups
            .flatMap(\.tasks).map(\.title).sorted()
    }

    @Test func tasksAreFilteredByParent() async throws {
        let bed = try await tracker()
        let trip = try await bed.details("ORG-1").task.id.uuidString

        #expect(try await titles(bed, TaskCondition(.parent, .isOneOf, ["org-1"])) == ["Flights", "Hotel"])
        #expect(try await titles(bed, TaskCondition(.parent, .isOneOf, [trip, "ORG-3"]))
            == ["Compare", "Flights", "Hotel"])
        #expect(try await titles(bed, TaskCondition(.parent, .isNot, ["ORG-1"])) == ["Compare", "Milk", "Trip"])
        #expect(try await titles(bed, TaskCondition(.parent, .hasNone)) == ["Milk", "Trip"])
        #expect(try await titles(bed, TaskCondition(.parent, .hasAny)) == ["Compare", "Flights", "Hotel"])
        // A Task without subtasks is a parent of nothing; one that does not exist is a mistake.
        #expect(try await titles(bed, TaskCondition(.parent, .isOneOf, ["ORG-4"])).isEmpty)
        await #expect(throws: CommandError.validation(
            field: "filter", message: "There is no Parent “ORG-9”. Give a Task key or a Task id.")) {
            try await titles(bed, TaskCondition(.parent, .isOneOf, ["ORG-9"]))
        }
    }

    @Test func anEarlierKeyOfTheParentStillFindsItsSubtasks() async throws {
        let bed = try await tracker()
        try await bed.run(MoveTaskToProject(task: "ORG-3", projectKey: "WORK"))

        #expect(try await titles(bed, TaskCondition(.parent, .isOneOf, ["ORG-3"])) == ["Compare"])
    }

    @Test func groupsByParentAreInManualOrderAndNameAParentThatIsHidden() async throws {
        let bed = try await tracker()
        try await bed.run(ReorderTasks(["ORG-3"], before: "ORG-1"))
        let open = ViewQuery(
            filter: TaskFilter(conditions: [TaskCondition(.text, .includesNone, ["Hotel"])]), grouping: .parent,
            showsEmptyGroups: true)

        #expect(try await view(bed, ViewQuery(grouping: .parent)).outline
            == ["Hotel: Compare", "Trip: Hotel, Flights", "No parent: Trip, Milk"])
        let result = try await view(bed, open)

        #expect(result.outline == ["Hotel: Compare", "Trip: Flights", "No parent: Trip, Milk"])
        #expect(result.parent(of: result.groups[0])?.key.description == "ORG-3")
        #expect(result.parent(of: result.groups[2]) == nil)
        let compare = try #require(result.groups[0].tasks.first)
        #expect(result.parent(of: compare)?.title == "Hotel")
    }

    @Test func aViewHasTheProgressOfItsTasksAlsoWhenTheirSubtasksAreHidden() async throws {
        let bed = try await tracker()
        try await bed.close("ORG-2")

        let result = try await view(bed, ViewQuery(
            filter: TaskFilter(conditions: [TaskCondition(.parent, .hasNone)]), closed: .hidden))

        let tasks = result.groups.flatMap(\.tasks)
        #expect(tasks.map { result.progress(of: $0) } == [TaskProgress(completed: 1, total: 2), nil])
    }

    @Test func aParentInTrashIsNoParent() async throws {
        let bed = try await tracker()
        let two = try await bed.details("ORG-2").task.id
        try await bed.run(DeleteTask(task: "ORG-1"))
        try await bed.run(RestoreFromTrash(item: two))

        let result = try await view(bed, ViewQuery(grouping: .parent))

        #expect(result.outline == ["No parent: Flights, Milk"])
        #expect(result.groups[0].tasks[0].parentID == nil)
    }

    @Test func theFilterMenuOffersTheParentsOfTasksInTheView() async throws {
        let bed = try await tracker()

        let all = try await bed.commands.execute(ListTaskProperties(), as: .user)[.parent]
        let work = try await bed.commands.execute(ListTaskProperties(within: .project("WORK")), as: .user)[.parent]

        #expect(all?.options.map(\.name) == ["Trip", "Hotel"])
        #expect(all?.options.map(\.detail) == ["ORG-1", "ORG-3"])
        #expect(all?.operators == [.isOneOf, .isNot, .hasNone, .hasAny])
        #expect(work?.options.map(\.name) == ["Hotel"])
    }

    /// Subtasks can be of another Project than their parent, so theirs count too.
    @Test func aParentLeavesTheStatusesOfItsProjectAndOfItsSubtasks() async throws {
        let bed = try await tracker()
        func property(_ parent: String) async throws -> Set<TaskProperty?> {
            let filter = TaskFilter(conditions: [TaskCondition(.parent, .isOneOf, [parent])])
            return Set(try await view(bed, .board(filter)).groups.map(\.property))
        }

        #expect(try await property("ORG-1") == [.status])
        #expect(try await property("ORG-4") == [.status])
        #expect(try await property("ORG-3") == [.statusCategory])
        let hotel = try await view(
            bed, .board(TaskFilter(conditions: [TaskCondition(.parent, .isOneOf, ["ORG-3"])])))
        #expect(hotel.groups.flatMap(\.tasks).map(\.title) == ["Compare"])
    }

    @Test func aSavedViewByParentSurvivesTheParentGoingToTrash() async throws {
        let bed = try await tracker()
        let milk = try await bed.details("ORG-4").task.id
        let filter = TaskFilter(conditions: [TaskCondition(.parent, .isOneOf, [" org-4 "])])

        let saved = try await bed.run(
            CreateSavedView(name: "Milk", settings: ViewSettings(query: ViewQuery(filter: filter))))
        #expect(saved.settings.query.filter?.conditions?.first?.values == [milk.uuidString])

        try await bed.create(NewTask(title: "Oat", fields: TaskFields(parent: "ORG-4")))
        #expect(try await view(bed, saved.settings.query).count == 1)
        try await bed.run(DeleteTask(task: "ORG-4"))
        #expect(try await view(bed, saved.settings.query).groups.allSatisfy { $0.tasks.isEmpty })
    }
}
