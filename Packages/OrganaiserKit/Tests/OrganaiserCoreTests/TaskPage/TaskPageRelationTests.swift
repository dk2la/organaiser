import OrganaiserCore
import Testing

/// The Relations of the open Task.
@MainActor
struct TaskPageRelationTests {
    private func page() async throws -> TaskPageTestbed {
        let bed = try await TaskPageTestbed()  // T-1
        for title in ["Order parts", "Paint", "Buy oat milk"] {
            _ = try await bed.commands.execute(CreateTask(title: title), as: .user)
        }
        return bed
    }

    private func id(_ key: String, _ bed: TaskPageTestbed) async throws -> OrganaiserCore.Task.ID {
        try await bed.commands.execute(GetTask(task: key), as: .user).task.id
    }

    @Test func relationsAreGroupedByKindAndRemovable() async throws {
        let bed = try await page()
        #expect(bed.model.relations.isEmpty)
        await bed.model.relate(.related, to: [try await id("T-3", bed)])
        await bed.model.relate(.blockedBy, to: [try await id("T-2", bed)])
        #expect(bed.model.relations.map(\.kind) == [.blockedBy, .related])
        #expect(bed.model.isBlocked)

        await bed.model.removeRelation(try #require(bed.model.relations.first?.relations.first))
        #expect(bed.model.relations.map(\.kind) == [.related])
        #expect(!bed.model.isBlocked)
        #expect(try await bed.commands.execute(GetTask(task: "T-2"), as: .user).relations.isEmpty)
    }

    @Test func aBlockerThatIsDoneNoLongerBlocks() async throws {
        let bed = try await page()
        await bed.model.relate(.blockedBy, to: [try await id("T-2", bed)])
        _ = try await bed.commands.execute(MoveTask(task: "T-2", category: .completed), as: .user)
        await bed.model.refresh()
        #expect(!bed.model.isBlocked)
        #expect(bed.model.relations.first?.relations.map(\.key.description) == ["T-2"])
    }

    @Test func aDuplicateClosesAndReopensWhenItIsNoneAnyMore() async throws {
        let bed = try await page()
        let before = bed.model.details?.status
        await bed.model.relate(.duplicateOf, to: [try await id("T-4", bed)])
        #expect(bed.model.details?.status.category == .canceled)
        await bed.model.removeRelation(try #require(bed.model.relations.first?.relations.first))
        #expect(bed.model.details?.status == before)
    }
}
