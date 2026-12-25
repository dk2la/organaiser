import Foundation
import OrganaiserCore
import Testing

/// Data from the version in which all Projects shared one set of Statuses.
struct ProjectStatusMigrationTests {
    private let org = OldTrackerData.project("Organaiser", "ORG")
    private static let oldNames = ["Backlog", "To Do", "In Progress", "On Hold", "Done", "Canceled"]

    private func store(_ records: [TrackerRecord], statuses: [String] = OldTrackerData.statuses) throws
        -> InMemoryTrackerStore {
        InMemoryTrackerStore(records: try OldTrackerData.records(statuses) + [.project(org)] + records)
    }

    @Test func aProjectGetsACopyOfTheSharedSetAndItsTasksKeepTheirStatus() async throws {
        let doneAt = Date(timeIntervalSince1970: 1_799_999_000)
        let paused = OldTrackerData.task(1, "Paused", in: 4, project: org)
        let finished = OldTrackerData.task(2, "Finished", in: 5, doneAt: doneAt, project: org)
        let loose = OldTrackerData.task(1, "Loose", in: 4)
        let commands = makeCommandLayer(store: try store([.task(paused), .task(finished), .task(loose)]))

        #expect(try await commands.statusNames() == Self.oldNames)
        #expect(try await commands.statuses().dropLast().map(\.id) == (1...5).map(OldTrackerData.id))
        let copies = try await commands.statuses("ORG")
        #expect(copies.map(\.name) == Self.oldNames)
        #expect(copies.map(\.category) == [.backlog, .unstarted, .started, .started, .completed, .canceled])
        #expect(copies.allSatisfy { $0.projectID == org.id })
        #expect(try await commands.board("ORG") == ["On Hold": ["Paused"], "Done": ["Finished"]])
        #expect(try await commands.statusName(of: "ORG-1") == "On Hold")
        #expect(try await commands.statusName(of: "T-1") == "On Hold")
        #expect(try await commands.execute(GetTask(task: "ORG-2"), as: .user).task.doneAt == doneAt)
        #expect(try await commands.execute(ListActivityLog(), as: .user).isEmpty)
    }

    /// Other devices work out the same ids, now and in every later version.
    @Test func theIdOfACopyNeverChanges() async throws {
        let id = try #require(UUID(uuidString: "6F9619FF-8B86-D011-B42D-00CF4FC964FF"))
        let project = Project(id: id, name: "Fixed", key: "FIX", createdAt: .distantPast)
        let store = InMemoryTrackerStore(records: try OldTrackerData.records() + [.project(project)])

        let backlog = try await makeCommandLayer(store: store).status("Backlog", in: "FIX")

        #expect(backlog.id.uuidString == "8A455576-A50C-83C8-A8D9-2E73DFC93354")
    }

    @Test func aProjectInTrashKeepsTheStatusesOfItsTasks() async throws {
        var trashed = org
        trashed.deletedAt = Date(timeIntervalSince1970: 1_799_999_000)
        var task = OldTrackerData.task(1, "Paused", in: 4, project: org)
        task.deletedAt = trashed.deletedAt
        task.deletedWithProject = true
        let commands = makeCommandLayer(store: InMemoryTrackerStore(
            records: try OldTrackerData.records() + [.project(trashed), .task(task)]))

        _ = try await commands.execute(RestoreFromTrash(item: org.id), as: .user)

        #expect(try await commands.statusName(of: "ORG-1") == "On Hold")
    }

    @Test func theSetsAreIndependentAfterTheMigration() async throws {
        let store = try store([
            .task(OldTrackerData.task(1, "Paused", in: 4, project: org)), .task(OldTrackerData.task(1, "Loose", in: 4))
        ])
        let commands = makeCommandLayer(store: store)

        // Changes of the shared set do not reach the Project…
        _ = try await commands.execute(RenameStatus(statusID: OldTrackerData.id(2), name: "Next"), as: .user)
        try await commands.execute(DeleteStatus(statusID: OldTrackerData.id(4)), as: .user)

        // …also after a restart.
        for commands in [commands, makeCommandLayer(store: store)] {
            #expect(try await commands.statusNames() == ["Backlog", "Next", "In Progress", "Done", "Canceled"])
            #expect(try await commands.statusNames("ORG") == Self.oldNames)
            #expect(try await commands.statusName(of: "ORG-1") == "On Hold")
            #expect(try await commands.statusName(of: "T-1") == "In Progress")
        }
    }

    @Test func aStatusDeletedFromOneProjectDoesNotComeBack() async throws {
        let store = try store([.task(OldTrackerData.task(1, "Paused", in: 4, project: org))])
        let commands = makeCommandLayer(store: store)

        try await commands.execute(
            DeleteStatus(statusID: try await commands.status("On Hold", in: "ORG").id), as: .user)

        for commands in [commands, makeCommandLayer(store: store), makeCommandLayer(store: store)] {
            #expect(try await commands.statusNames("ORG")
                == ["Backlog", "To Do", "In Progress", "Done", "Canceled"])
            #expect(try await commands.statusNames() == Self.oldNames)
            #expect(try await commands.statusName(of: "ORG-1") == "In Progress")
        }
        try await commands.execute(UndoChange(entryID: try await commands.lastEntry().id), as: .user)
        #expect(try await makeCommandLayer(store: store).statusName(of: "ORG-1") == "On Hold")
    }

    @Test func loadingAgainGivesTheSame() async throws {
        let store = try store([.task(OldTrackerData.task(1, "Paused", in: 4, project: org))])
        let once = try await makeCommandLayer(store: store).statuses("ORG")
        let stored = Set(try await store.load())

        #expect(try await makeCommandLayer(store: store).statuses("ORG") == once)
        #expect(Set(try await store.load()) == stored)
    }

    // MARK: Undo

    @Test func anOldMoveBetweenStatusesOfAProjectCanBeUndone() async throws {
        let after = OldTrackerData.task(1, "Sketch", in: 4, project: org)
        var before = after
        before.statusID = OldTrackerData.id(3)
        let entry = OldTrackerData.entry("move_task", [RecordChange(before: .task(before), after: .task(after))])
        let commands = makeCommandLayer(store: try store([.task(after), .activityEntry(entry)]))

        try await commands.execute(UndoChange(entryID: entry.id), as: .user)

        #expect(try await commands.statusName(of: "ORG-1") == "In Progress")
    }

    @Test func undoingAnOldChangeThatWouldPutATaskIntoAStatusOfAnotherSetIsRefused() async throws {
        // On Hold was deleted when it was shared: undoing that restores only the one for Tasks without a Project.
        let after = OldTrackerData.task(1, "Sketch", in: 1, project: org)
        var before = after
        before.statusID = OldTrackerData.id(4)
        let deletion = try #require(try OldTrackerData.entry("delete_status", [(OldTrackerData.onHold, nil)])
            .changes.first)
        let entry = OldTrackerData.entry(
            "delete_status", [deletion, RecordChange(before: .task(before), after: .task(after))])
        let commands = makeCommandLayer(store: try store(
            [.task(after), .activityEntry(entry)],
            statuses: OldTrackerData.statuses.filter { $0 != OldTrackerData.onHold }))

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(UndoChange(entryID: entry.id), as: .user)
        }

        #expect(error?.localizedDescription == "This change can no longer be undone: Task ORG-1 would be in "
            + "“On Hold”, which is a Status of the Tasks without a Project, and each Project has its own Statuses now.")
        #expect(try await commands.statusName(of: "ORG-1") == "Backlog")
    }

    @Test func theOldCreationOfAProjectCanBeUndone() async throws {
        let entry = OldTrackerData.entry("create_project", [RecordChange(before: nil, after: .project(org))])
        let store = try store([.activityEntry(entry)])
        let commands = makeCommandLayer(store: store)
        #expect(try await commands.statusNames("ORG") == Self.oldNames)

        try await commands.execute(UndoChange(entryID: entry.id), as: .user)

        #expect(try await commands.execute(ListProjects(), as: .user).isEmpty)
        #expect(try await store.load().compactMap(\.projectOfStatus).isEmpty)
    }

    @Test func undoingTheOldPermanentDeletionOfAProjectGivesItItsStatuses() async throws {
        var trashed = org
        trashed.deletedAt = Date(timeIntervalSince1970: 1_799_999_000)
        var task = OldTrackerData.task(1, "Paused", in: 4, project: org)
        task.deletedAt = trashed.deletedAt
        task.deletedWithProject = true
        let entry = OldTrackerData.entry("delete_from_trash", [
            RecordChange(before: .project(trashed), after: nil), RecordChange(before: .task(task), after: nil)
        ])
        let store = InMemoryTrackerStore(records: try OldTrackerData.records() + [.activityEntry(entry)])
        let commands = makeCommandLayer(store: store)

        try await commands.execute(UndoChange(entryID: entry.id), as: .user)
        _ = try await commands.execute(RestoreFromTrash(item: org.id), as: .user)

        #expect(try await commands.statusName(of: "ORG-1") == "On Hold")
        #expect(try await makeCommandLayer(store: store).statusName(of: "ORG-1") == "On Hold")
    }
}

extension TrackerRecord {
    /// The Project of a Status in the set of a Project; nil for every other record.
    var projectOfStatus: Project.ID? {
        guard case .status(let status) = self else { return nil }
        return status.projectID
    }
}
