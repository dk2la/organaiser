import Foundation
import OrganaiserCore
import Testing

/// Creating subtasks, and making existing Tasks subtasks of others.
struct SubtaskTests {
    @Test func aNewSubtaskTakesTheProjectAndPriorityOfItsParent() async throws {
        let bed = try await SubtaskBed()
        try await bed.run(CreateTask(title: "Trip", projectKey: "ORG", priority: .high))

        let subtask = try await bed.run(CreateTask(title: "Flights", parent: "org-1"))
        let own = try await bed.run(CreateTask(title: "Visa", projectKey: "WORK", priority: .low, parent: "ORG-1"))

        #expect(subtask.key.description == "ORG-2")
        #expect(subtask.priority == .high)
        #expect(own.key.description == "WORK-1")
        #expect(own.priority == .low)
        let trip = try await bed.details("ORG-1")
        #expect(trip.parent == nil)
        #expect(trip.subtasks.map(\.key.description) == ["ORG-2", "WORK-1"])
        #expect(trip.subtasks.map(\.title) == ["Flights", "Visa"])
        #expect(trip.subtasks.map(\.status.category) == [.backlog, .backlog])
        #expect(try await bed.details("ORG-2").parent?.title == "Trip")
    }

    @Test func oneCallCreatesATaskWithItsSubtasksAtEveryDepth() async throws {
        let bed = try await SubtaskBed()

        let created = try await bed.run(CreateTasks([
            NewTask(title: "Trip", fields: TaskFields(projectKey: "ORG", priority: .urgent), subtasks: [
                NewTask(title: "Book", subtasks: [NewTask(title: "Flights"), NewTask(title: "Hotel")]),
                NewTask(title: "Pack", fields: TaskFields(priority: .low))
            ]),
            NewTask(title: "Buy milk")
        ]))

        #expect(created.map(\.title) == ["Trip", "Book", "Flights", "Hotel", "Pack", "Buy milk"])
        #expect(created.map(\.key.description) == ["ORG-1", "ORG-2", "ORG-3", "ORG-4", "ORG-5", "T-1"])
        #expect(created.map(\.priority) == [.urgent, .urgent, .urgent, .urgent, .low, nil])
        #expect(try await bed.subtasks("ORG-1") == ["ORG-2", "ORG-5"])
        #expect(try await bed.subtasks("ORG-2") == ["ORG-3", "ORG-4"])
        try await bed.undo()
        #expect(try await bed.openKeys().isEmpty)
    }

    @Test func aMistakeInANestedSubtaskIsNamedAndCreatesNothing() async throws {
        let bed = try await SubtaskBed()

        let empty = await bed.message {
            try await bed.create(.tree("Trip", in: "ORG", .tree("Book", .tree("Flights"), .tree(" "))))
        }
        let twoParents = await bed.message {
            try await bed.create(NewTask(title: "Trip", subtasks: [
                NewTask(title: "Book", fields: TaskFields(parent: "ORG-1"))
            ]))
        }

        #expect(empty == "tasks[0].subtasks[0].subtasks[1]: A Task needs a title. Nothing was changed.")
        #expect(twoParents == """
            tasks[0].subtasks[0] (Book): A Task listed in subtasks is a subtask of that Task: leave parent out. \
            Nothing was changed.
            """)
        #expect(try await bed.openKeys().isEmpty)
    }

    @Test func anExistingTaskIsMadeASubtaskAndDetachedAndKeepsItsOwnFields() async throws {
        let bed = try await SubtaskBed()
        try await bed.create(
            NewTask(title: "Trip", fields: TaskFields(projectKey: "ORG", priority: .high)),
            NewTask(title: "Visa", fields: TaskFields(projectKey: "WORK")), NewTask(title: "Pack"))

        try await bed.update(
            TaskUpdate(task: "WORK-1", fields: TaskFields(parent: "ORG-1")),
            TaskUpdate(task: "T-1", fields: TaskFields(parent: "ORG-1")))

        #expect(try await bed.subtasks("ORG-1") == ["WORK-1", "T-1"])
        #expect(try await bed.details("WORK-1").task.priority == nil)

        try await bed.update(TaskUpdate(task: "WORK-1", clear: [.parent]))
        #expect(try await bed.parent("WORK-1") == nil)
        #expect(try await bed.subtasks("ORG-1") == ["T-1"])
        try await bed.undo()
        #expect(try await bed.parent("WORK-1") == "ORG-1")
    }

    @Test func aLoopIsRefused() async throws {
        let bed = try await SubtaskBed()
        try await bed.create(.tree("One", in: "ORG", .tree("Two", .tree("Three"))))

        let itself = await bed.message {
            try await bed.update(TaskUpdate(task: "ORG-1", fields: TaskFields(parent: "ORG-1")))
        }
        let below = await bed.message {
            try await bed.update(TaskUpdate(task: "ORG-1", fields: TaskFields(parent: "ORG-3")))
        }

        #expect(itself == "updates[0] (ORG-1): A Task cannot be its own subtask. Nothing was changed.")
        #expect(below == """
            updates[0] (ORG-1): ORG-3 is itself a subtask of ORG-1, directly or through others, so it cannot be its \
            parent. Nothing was changed.
            """)
        #expect(try await bed.parent("ORG-1") == nil)
    }

    /// Restoring the Task in between would close the loop.
    @Test func aLoopThroughATaskInTrashIsRefusedToo() async throws {
        let bed = try await SubtaskBed()
        try await bed.create(.tree("One", in: "ORG", .tree("Two", .tree("Three"))))
        let two = try await bed.details("ORG-2").task.id
        try await bed.run(DeleteTask(task: "ORG-2"))
        let trashed = try #require(try await bed.commands.lastEntry().changes.compactMap(\.after)
            .compactMap { if case .task(let task) = $0 { task } else { nil } }.first { $0.title == "Three" })
        try await bed.run(RestoreFromTrash(item: trashed.id))

        await #expect(throws: CommandError.self) {
            try await bed.update(TaskUpdate(task: "ORG-1", fields: TaskFields(parent: "ORG-3")))
        }
        try await bed.run(RestoreFromTrash(item: two))
        #expect(try await bed.parent("ORG-3") == "ORG-2")
    }

    @Test func aParentThatDoesNotExistOrIsInTrashIsRefused() async throws {
        let bed = try await SubtaskBed()
        try await bed.create(.tree("One"), .tree("Two"))
        try await bed.run(DeleteTask(task: "T-2"))

        for parent in ["T-2", "T-9"] {
            await #expect(throws: CommandError.self) {
                try await bed.run(CreateTask(title: "Sub", parent: parent))
            }
            await #expect(throws: CommandError.self) {
                try await bed.update(TaskUpdate(task: "T-1", fields: TaskFields(parent: parent)))
            }
        }
    }

    @Test func aPromotedChecklistItemIsASubtask() async throws {
        let bed = try await SubtaskBed()
        try await bed.run(CreateTask(title: "Trip", projectKey: "ORG", priority: .high))
        let trip = try await bed.run(AddChecklistItem(task: "ORG-1", title: "Flights"))

        let promoted = try await bed.run(PromoteChecklistItem(task: "ORG-1", item: trip.checklistItems[0].id))

        #expect(promoted.priority == .high)
        #expect(promoted.projectID == trip.projectID)
        #expect(try await bed.subtasks("ORG-1") == ["ORG-2"])
        #expect(try await bed.details("ORG-1").task.checklistItems.isEmpty)
        try await bed.undo()
        #expect(try await bed.subtasks("ORG-1").isEmpty)
        #expect(try await bed.details("ORG-1").task.checklistItems.map(\.title) == ["Flights"])
    }

    @Test func progressIsCompletedOutOfDirectSubtasksThatAreNotCanceled() async throws {
        let bed = try await SubtaskBed()
        try await bed.create(.tree("Trip", in: "ORG", .tree("A", .tree("Deep")), .tree("B"), .tree("C"), .tree("D")))
        #expect(try await bed.details("ORG-1").progress == TaskProgress(completed: 0, total: 4))
        try await bed.close("ORG-3")
        #expect(try await bed.details("ORG-1").progress == TaskProgress(completed: 0, total: 4))
        try await bed.close("ORG-4")
        try await bed.close("ORG-5", as: .canceled)
        try await bed.run(AddRelation(task: "ORG-6", kind: .duplicateOf, others: ["ORG-2"]))

        #expect(try await bed.details("ORG-1").progress == TaskProgress(completed: 1, total: 2))
        #expect(try await bed.details("ORG-4").progress == nil)
        try await bed.close("ORG-3", as: .canceled)
        #expect(try await bed.details("ORG-2").progress == nil)
    }

    /// Only the parents after the whole call count.
    @Test(arguments: [false, true])
    func aParentAndItsSubtaskSwapPlacesInAnyOrder(isReversed: Bool) async throws {
        let bed = try await SubtaskBed()
        try await bed.create(.tree("One", in: "ORG", .tree("Two")))
        let updates = [
            TaskUpdate(task: "ORG-1", fields: TaskFields(parent: "ORG-2")), TaskUpdate(task: "ORG-2", clear: [.parent])
        ]

        try await bed.run(UpdateTasks(isReversed ? updates.reversed() : updates))

        #expect(try await bed.parent("ORG-1") == "ORG-2")
        #expect(try await bed.parent("ORG-2") == nil)
    }

    @Test(arguments: [false, true])
    func aLoopThatSeveralUpdatesMakeTogetherIsRefused(isReversed: Bool) async throws {
        let bed = try await SubtaskBed()
        try await bed.create(.tree("One", in: "ORG"), .tree("Two", in: "ORG"))
        let updates = [
            TaskUpdate(task: "ORG-1", fields: TaskFields(parent: "ORG-2")),
            TaskUpdate(task: "ORG-2", fields: TaskFields(parent: "ORG-1"))
        ]

        let message = await bed.message {
            try await bed.run(UpdateTasks(isReversed ? updates.reversed() : updates))
        }

        #expect(message?.contains("directly or through others, so it cannot be its parent") == true)
        #expect(try await bed.parent("ORG-1") == nil)
    }

    /// Leaving a field out means the parent's; `clear` means none.
    @Test func aNewSubtaskCanBeWithoutWhatItsParentHas() async throws {
        let bed = try await SubtaskBed()
        _ = try await bed.commands.epic("Launch", in: "ORG")
        try await bed.run(SetUpSprints(projectKey: "ORG", isOn: true))
        try await bed.create(NewTask(title: "Trip", fields: TaskFields(
            projectKey: "ORG", category: .unstarted, priority: .high, epic: "Launch", sprint: "current")))

        try await bed.create(
            NewTask(title: "Plain", fields: TaskFields(category: .unstarted, parent: "ORG-1"),
                    clear: [.priority, .epic, .sprint]),
            NewTask(title: "Loose", fields: TaskFields(parent: "ORG-1"), clear: [.projectKey]),
            NewTask(title: "Day", fields: TaskFields(projectKey: "ORG", priority: .low), subtasks: [
                NewTask(title: "Hour", clear: [.priority])
            ]))
        try await bed.run(CreateTask(title: "Single", parent: "ORG-1", clear: [.priority]))

        let plain = try await bed.details("ORG-2")
        #expect(plain.parent?.key.description == "ORG-1")
        #expect(plain.task.priority == nil)
        #expect(plain.epic == nil)
        #expect(plain.task.sprintID == nil)
        #expect(try await bed.details("T-1").task.priority == .high)
        #expect(try await bed.parent("T-1") == "ORG-1")
        #expect(try await bed.details("ORG-4").task.priority == nil)
        #expect(try await bed.details("ORG-5").task.priority == nil)
        #expect(try await bed.details("ORG-5").epic?.name == "Launch")

        for new in [
            NewTask(title: "Both", fields: TaskFields(priority: .low), clear: [.priority]),
            NewTask(title: "Top", subtasks: [NewTask(title: "Below", clear: [.parent])])
        ] {
            await #expect(throws: CommandError.self) { try await bed.create(new) }
        }
    }
}

/// Titles from a list pasted from elsewhere.
struct PastedListTests {
    @Test(arguments: [
        ("Milk\nEggs", ["Milk", "Eggs"]),
        ("  Milk \r\n\r\n\t\r\nEggs\n", ["Milk", "Eggs"]),
        ("- Milk\n* Eggs\n+ Flour\n• Sugar\n•Salt\n– Oil", ["Milk", "Eggs", "Flour", "Sugar", "Salt", "Oil"]),
        ("1. Milk\n2) Eggs\n(3) Flour\n10. Sugar", ["Milk", "Eggs", "Flour", "Sugar"]),
        ("- [ ] Milk\n- [x] Eggs\n* [X] Flour\n[ ] Sugar\n1. [ ] Salt\n☐ Oil\n✅ Rice", [
            "Milk", "Eggs", "Flour", "Sugar", "Salt", "Oil", "Rice"
        ]),
        ("  - Nested\n\t1. Too", ["Nested", "Too"]),
        // A title that only looks like it starts with a mark.
        ("2027 plans\n3D print\n1.5 litres of milk\n-5 degrees\n*Bold* move\n[x](link)", [
            "2027 plans", "3D print", "1.5 litres of milk", "-5 degrees", "*Bold* move", "[x](link)"
        ]),
        ("-\n1.\n- [ ]\n•", []),
        ("Купить молоко\n— Позвонить", ["Купить молоко", "Позвонить"]),
        ("", [])
    ])
    func eachLineIsATitleWithoutItsMark(text: String, titles: [String]) {
        #expect(PastedList.titles(in: text) == titles)
    }
}
