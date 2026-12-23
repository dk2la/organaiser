import Foundation
import OrganaiserCore
import Testing

/// Relations in views: which Tasks are blocked, and filtering by Relation.
struct RelationViewTests {
    private func titles(_ bed: RelationBed, _ filterOperator: FilterOperator, _ values: String...) async throws
        -> Set<String> {
        let filter = TaskFilter(conditions: [TaskCondition(.relation, filterOperator, values)])
        let view = try await bed.commands.execute(ListTasks(ViewQuery(filter: filter, closed: .all)), as: .user)
        return Set(view.groups.flatMap(\.tasks).map(\.title))
    }

    @Test func aViewKnowsWhichOfItsTasksAreBlocked() async throws {
        let bed = try await RelationBed()
        try await bed.add("T-1", .blockedBy, "T-2")
        try await bed.add("T-2", .blockedBy, "T-3")
        let blocked = {
            let view = try await bed.commands.execute(ListTasks(), as: .user)
            return view.groups.flatMap(\.tasks).filter(view.isBlocked).map(\.title)
        }
        #expect(try await blocked() == ["One", "Two"])

        try await bed.move("T-3", to: .completed)
        #expect(try await blocked() == ["One"])
        _ = try await bed.commands.execute(DeleteTask(task: "T-2"), as: .user)
        #expect(try await blocked().isEmpty)
    }

    @Test func tasksAreFilteredByRelation() async throws {
        let bed = try await RelationBed()
        for title in ["Four", "Five"] { try await bed.create(title) }
        try await bed.add("T-1", .blocks, "T-2")
        try await bed.add("T-2", .related, "T-3")
        try await bed.add("T-4", .duplicateOf, "T-3")

        #expect(try await titles(bed, .includesAny, "blocked") == ["Two"])
        #expect(try await titles(bed, .includesAny, "blocking") == ["One"])
        #expect(try await titles(bed, .includesAny, "related") == ["Two", "Three"])
        #expect(try await titles(bed, .includesAny, "duplicate") == ["Four"])
        #expect(try await titles(bed, .includesAny, "duplicated") == ["Three"])
        #expect(try await titles(bed, .includesAny, "Blocked", "duplicate") == ["Two", "Four"])
        #expect(try await titles(bed, .includesAll, "related", "duplicated") == ["Three"])
        #expect(try await titles(bed, .includesNone, "blocked", "related") == ["One", "Four", "Five"])
        #expect(try await titles(bed, .hasAny) == ["One", "Two", "Three", "Four"])
        #expect(try await titles(bed, .hasNone) == ["Five"])
    }

    /// As with the mark: what is done holds nothing up.
    @Test func aClosedBlockerNoLongerCounts() async throws {
        let bed = try await RelationBed()
        try await bed.add("T-1", .blocks, "T-2")

        try await bed.move("T-1", to: .canceled)

        #expect(try await titles(bed, .includesAny, "blocked", "blocking").isEmpty)
    }

    @Test func theFilterMenuOffersTheKindsOfRelation() async throws {
        let bed = try await RelationBed()

        let info = try #require(try await bed.commands.execute(ListTaskProperties(), as: .user)[.relation])

        #expect(info.name == "Relation")
        #expect(info.options.map(\.name) == ["Blocked", "Blocking", "Related", "Duplicate", "Has duplicates"])
        #expect(info.operators == [.includesAny, .includesAll, .includesNone, .hasNone, .hasAny])
        #expect(info.nameOfNone == "No Relation")
        #expect(info.canBeUnset)
        await #expect(throws: CommandError.self) {
            _ = try await bed.commands.execute(ListTasks(ViewQuery(grouping: .relation)), as: .user)
        }
    }
}
