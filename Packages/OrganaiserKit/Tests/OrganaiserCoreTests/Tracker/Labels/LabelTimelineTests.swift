import Foundation
import OrganaiserCore
import Testing

/// What the timeline of a Task and `⌘Z` make of labels.
struct LabelTimelineTests {
    private let clock = FixedWallClock(now: day(0, hour: 10))

    /// What the timeline that `get_task` returns says after the creation of the Task.
    private func story(_ commands: CommandLayer, _ task: String = "ORG-1") async throws -> [String] {
        try await commands.execute(GetTask(task: task), as: .user).timeline.items.dropFirst().map(\.text)
    }

    private func tracker() async throws -> CommandLayer {
        let commands = try await CommandLayer.withLabels(CommandLayer(store: InMemoryTrackerStore(), clock: clock))
        _ = try await commands.execute(CreateTask(title: "Plan", projectKey: "ORG"), as: .user)
        return commands
    }

    @Test func theTimelineTellsWhichLabelsWereAddedAndRemoved() async throws {
        let commands = try await tracker()

        clock.advance(by: 60)
        try await commands.update("ORG-1", TaskFields(priority: .high, addLabels: ["Idea", "Bug"]))
        clock.advance(by: 60)
        try await commands.update("ORG-1", TaskFields(addLabels: ["Design"], removeLabels: ["Idea"]))
        clock.advance(by: 60)
        try await commands.undoLastEntry()
        clock.advance(by: 60)
        try await commands.update("ORG-1", clear: [.labels])

        let told = try await story(commands)
        #expect(told == [
            "Set the priority to High, added the labels “Bug”, “Idea”",
            "Added the label “Design” and removed the label “Idea”",
            "Undo: added the label “Idea” and removed the label “Design”",
            "Removed the labels “Bug”, “Idea”"
        ])
    }

    @Test func labelsHaveTheNamesTheyHadThenAlsoWhenTheyAreDeleted() async throws {
        let commands = try await tracker()
        clock.advance(by: 60)
        try await commands.update("ORG-1", TaskFields(addLabels: ["Bug"]))
        _ = try await commands.execute(EditLabel(label: "Bug", name: "Defect"), as: .user)
        clock.advance(by: 60)
        try await commands.update("ORG-1", TaskFields(removeLabels: ["Defect"]))
        try await commands.execute(DeleteLabel(label: "Defect"), as: .user)

        let told = try await story(commands)
        #expect(told == ["Added the label “Bug”", "Removed the label “Defect”"])
    }

    @Test func aMoveTellsOnlyTheLabelsThatWereLost() async throws {
        let commands = try await tracker()
        try await commands.label("Sync", in: "ORG")
        clock.advance(by: 60)
        try await commands.update("ORG-1", TaskFields(labels: ["Design", "Sync"]))

        clock.advance(by: 60)
        _ = try await commands.execute(MoveTaskToProject(task: "ORG-1", projectKey: "WORK"), as: .user)

        let told = try await story(commands, "WORK-1")
        #expect(told.last == "Moved to Project “Work” as WORK-1, removed the label “Sync”")
    }

    @Test func undoingTheLastChangeCoversLabels() async throws {
        let commands = try await tracker()
        try await commands.execute(DeleteLabel(label: "Bug"), as: .user)
        #expect(try await !commands.labelNames().contains("Bug"))

        _ = try await commands.execute(UndoLastChange(), as: .user)

        #expect(try await commands.labelNames().contains("Bug"))
    }
}
