import Foundation
import OrganaiserCore
import Testing

struct UpdateTasksTests {
    private let friday = Day(year: 2027, month: 1, day: 15)

    /// Projects ORG (with a Status “Review” in Started) and WORK; Tasks ORG-1, ORG-2 and T-1.
    private func commandsWithTasks() async throws -> CommandLayer {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        _ = try await commands.execute(
            CreateStatus(name: "Review", category: .started, projectKey: "ORG"), as: .user)
        _ = try await commands.execute(CreateTasks([
            NewTask(title: "One", fields: TaskFields(
                projectKey: "ORG", description: "Text", priority: .low, deadline: friday, plannedDate: friday)),
            NewTask(title: "Two", fields: TaskFields(projectKey: "ORG", priority: .low)),
            NewTask(title: "Three")
        ]), as: .user)
        return commands
    }

    private func task(_ key: String, in commands: CommandLayer) async throws -> Task {
        try await commands.execute(GetTask(task: key), as: .user).task
    }

    private func failure(of updates: [TaskUpdate], in commands: CommandLayer) async throws -> CommandError? {
        let count = try await commands.execute(ListActivityLog(), as: .user).count
        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(UpdateTasks(updates), as: .user)
        }
        #expect(try await commands.execute(ListActivityLog(), as: .user).count == count)
        return error
    }

    @Test func eachTaskGetsItsOwnValuesAndKeepsTheRest() async throws {
        let commands = try await commandsWithTasks()

        let updated = try await commands.execute(UpdateTasks([
            TaskUpdate(task: "ORG-2", title: "Second", fields: TaskFields(priority: .high)),
            TaskUpdate(task: "org-1", fields: TaskFields(description: "New text"), clear: [.deadline, .priority]),
            TaskUpdate(task: "T-1", fields: TaskFields(plannedDate: friday))
        ]), as: .user)

        #expect(updated.map(\.title) == ["Second", "One", "Three"])
        #expect(updated.map(\.priority) == [.high, nil, nil])
        #expect(updated.map(\.deadline) == [nil, nil, nil])
        #expect(updated.map(\.plannedDate) == [nil, friday, friday])
        #expect(updated.map(\.description) == [nil, "New text", nil])
        #expect(try await task("ORG-1", in: commands) == updated[1])
    }

    @Test func everyOptionalFieldCanBeCleared() async throws {
        let commands = try await commandsWithTasks()

        let cleared = try await commands.execute(
            UpdateTasks([TaskUpdate(task: "ORG-1", clear: ClearableTaskField.allCases)]), as: .user)[0]

        #expect(cleared.key.description == "T-2")
        #expect(cleared.projectID == nil)
        #expect(cleared.description == nil)
        #expect(cleared.priority == nil)
        #expect(cleared.deadline == nil)
        #expect(cleared.plannedDate == nil)
    }

    @Test func aStatusNameMeansTheOneOfTheTasksOwnProject() async throws {
        let commands = try await commandsWithTasks()

        let updated = try await commands.execute(UpdateTasks([
            TaskUpdate(task: "ORG-1", fields: TaskFields(status: "done")),
            TaskUpdate(task: "T-1", fields: TaskFields(status: " Done ")),
            TaskUpdate(task: "ORG-2", fields: TaskFields(category: .canceled))
        ]), as: .user)

        #expect(try await commands.statusName(of: "ORG-1") == "Done")
        #expect(try await commands.statusName(of: "T-1") == "Done")
        #expect(try await commands.statusName(of: "ORG-2") == "Canceled")
        #expect(updated[0].statusID != updated[1].statusID)
        #expect(updated[0].doneAt != nil)
        #expect(updated[2].canceledAt != nil)
    }

    @Test func aStatusGivenWithAProjectIsOneOfTheNewProject() async throws {
        let commands = try await commandsWithTasks()

        let updated = try await commands.execute(UpdateTasks([
            TaskUpdate(task: "T-1", fields: TaskFields(projectKey: "ORG", status: "Review")),
            TaskUpdate(task: "ORG-1", fields: TaskFields(status: "In Progress"), clear: [.projectKey])
        ]), as: .user)

        #expect(updated.map(\.key.description) == ["ORG-3", "T-2"])
        #expect(try await commands.statusName(of: "T-1") == "Review")
        #expect(try await commands.statusName(of: "ORG-1") == "In Progress")
        let error = try await failure(
            of: [TaskUpdate(task: "ORG-3", fields: TaskFields(projectKey: "WORK", status: "Review"))], in: commands)
        #expect(error?.localizedDescription == """
            updates[0] (ORG-3): Project WORK has no Status “Review”. The Statuses are “Backlog”, “To Do”, \
            “In Progress”, “Done”, “Canceled”. Nothing was changed.
            """)
    }

    @Test func withoutAStatusAMovedTaskTakesTheCounterpartOfItsStatus() async throws {
        let commands = try await commandsWithTasks()
        _ = try await commands.execute(UpdateTasks([
            TaskUpdate(task: "ORG-1", fields: TaskFields(status: "Review")),
            TaskUpdate(task: "ORG-2", fields: TaskFields(status: "To Do"))
        ]), as: .user)

        _ = try await commands.execute(UpdateTasks(["ORG-1", "ORG-2"].map {
            TaskUpdate(task: $0, fields: TaskFields(projectKey: "WORK"))
        }), as: .user)

        #expect(try await commands.statusName(of: "WORK-1") == "In Progress")
        #expect(try await commands.statusName(of: "WORK-2") == "To Do")
    }

    @Test func allChangesAreOneEntryAndOneUndo() async throws {
        let commands = try await commandsWithTasks()
        let before = [try await task("ORG-1", in: commands), try await task("T-1", in: commands)]

        _ = try await commands.execute(UpdateTasks([
            TaskUpdate(task: "ORG-1", fields: TaskFields(projectKey: "WORK", status: "Done"), clear: [.deadline]),
            TaskUpdate(task: "T-1", title: "Third", fields: TaskFields(priority: .high))
        ]), as: .agent(name: "Claude"))

        let entry = try await commands.lastEntry()
        #expect(entry.commandName == "update_tasks")
        #expect(entry.actor == .agent(name: "Claude"))
        #expect(entry.arguments == """
            {"updates":[{"clear":["deadline"],"projectKey":"WORK","status":"Done","task":"ORG-1"},\
            {"priority":"high","task":"T-1","title":"Third"}]}
            """)
        try await commands.execute(UndoChange(entryID: entry.id), as: .user)
        #expect([try await task("ORG-1", in: commands), try await task("T-1", in: commands)] == before)
    }

    // MARK: Invalid items

    @Test func anInvalidItemIsNamedAndNothingChanges() async throws {
        let commands = try await commandsWithTasks()
        let valid = TaskUpdate(task: "ORG-1", title: "Changed", fields: TaskFields(projectKey: "WORK"))
        let impossible = Day(year: 2027, month: 2, day: 30)
        let cases: [(TaskUpdate, String)] = [
            (TaskUpdate(task: "ORG-99"), "updates[1] (ORG-99): The Task “ORG-99” was not found."),
            (TaskUpdate(task: "ORG-2", title: " "), "updates[1] (ORG-2): A Task needs a title."),
            (TaskUpdate(task: "ORG-2", fields: TaskFields(deadline: impossible)),
             "updates[1] (ORG-2): 2027-02-30 is not a valid day."),
            (TaskUpdate(task: "ORG-2", fields: TaskFields(priority: .low), clear: [.priority]),
             "updates[1] (ORG-2): Give a priority or clear it, not both."),
            (TaskUpdate(task: "ORG-2", fields: TaskFields(projectKey: "WORK"), clear: [.projectKey]),
             "updates[1] (ORG-2): Give a projectKey or clear it, not both."),
            (TaskUpdate(task: "ORG-2", fields: TaskFields(status: "Done", category: .completed)),
             "updates[1] (ORG-2): Give either a status or a category, not both.")
        ]

        for (invalid, message) in cases {
            let error = try await failure(of: [valid, invalid], in: commands)
            #expect(error?.localizedDescription == message + " Nothing was changed.")
        }

        #expect(try await task("ORG-1", in: commands).title == "One")
        #expect(try await task("ORG-1", in: commands).key.description == "ORG-1")
    }

    @Test func aStatusOfAnotherSetIsRefused() async throws {
        let commands = try await commandsWithTasks()
        let review = try await commands.status("Review", in: "ORG")

        let error = try await failure(
            of: [TaskUpdate(task: "T-1", fields: TaskFields(status: review.id.uuidString))], in: commands)

        guard case .item("updates[0]", "T-1", .validation(field: "status", _)) = error else {
            Issue.record("Unexpected error: \(String(describing: error))")
            return
        }
    }

    @Test func theSameTaskTwiceIsAnErrorAlsoByItsIDOrAnOldKey() async throws {
        let commands = try await commandsWithTasks()
        let moved = try await commands.execute(MoveTaskToProject(task: "T-1", projectKey: "WORK"), as: .user)

        for reference in ["WORK-1", "T-1", moved.id.uuidString] {
            let error = try await failure(
                of: [TaskUpdate(task: "work-1", title: "A"), TaskUpdate(task: reference, title: "B")], in: commands)
            #expect(error?.localizedDescription == """
                updates[1] (WORK-1): updates[0] already changes this Task; give each Task once. Nothing was changed.
                """)
        }
    }

    @Test func anEmptyListIsAnError() async throws {
        let error = await #expect(throws: CommandError.self) {
            try await makeCommandLayer().execute(UpdateTasks([]), as: .user)
        }
        #expect(error?.field == "updates")
    }
}
