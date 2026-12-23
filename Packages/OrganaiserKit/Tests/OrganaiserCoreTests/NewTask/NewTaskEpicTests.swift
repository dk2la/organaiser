import Foundation
import OrganaiserCore
import Testing

/// The epic and the milestone of a Task in the dialog.
@MainActor
struct NewTaskEpicTests {
    private let bed = NewTaskTestbed()

    @Test func anEpicIsOfferedOnlyWhereTheProjectHasOne() async throws {
        _ = try await bed.project("Home", "HOME")
        _ = try await bed.project("Work", "WORK")
        try await bed.commands.epic("Launch", in: "WORK", milestones: ["Beta"])
        try await bed.commands.epic("Polish", in: "WORK")
        let model = await bed.open(.new(TaskFields(projectKey: "WORK", milestone: "Beta")))
        #expect(model.values?.epic?.name == "Launch")
        #expect(model.values?.milestone?.name == "Beta")

        try await model.set(.epic, typing: "pol")
        #expect(model.values?.epic?.name == "Polish")
        #expect(model.values?.milestone == nil)
        #expect(model.leftOut.isEmpty)
        model.title = "Paint"
        model.createsMore = true
        await model.create()
        #expect(try await bed.commands.place(of: "WORK-1") == "Polish / -")

        try await model.set(.epic, typing: "launch")
        try await model.set(.project, typing: "home")
        #expect(!model.properties.contains(.epic))
        #expect(model.leftOut == ["Epic"])
        model.title = "Clean"
        await model.create()
        #expect(try await bed.commands.place(of: "HOME-1") == "- / -")
    }

    @Test func aNewSubtaskShowsTheEpicOfItsParent() async throws {
        _ = try await bed.project("Work", "WORK")
        try await bed.commands.epic("Launch", in: "WORK", milestones: ["Beta"])
        _ = try await bed.commands.execute(CreateTasks([NewTask(title: "Trip", fields: TaskFields(
            projectKey: "WORK", epic: "Launch", milestone: "Beta"))]), as: .user)
        let model = await bed.open(.new(TaskFields(parent: "WORK-1")))
        #expect(model.values?.epic?.name == "Launch")
        #expect(model.values?.milestone == nil)
    }

    @Test func aDraftKeepsItsEpicAndMilestoneWhenTheyAreRenamed() async throws {
        _ = try await bed.project("Work", "WORK")
        try await bed.commands.epic("Launch", in: "WORK", milestones: ["Beta"])
        _ = try await bed.commands.execute(SaveDraft(NewTask(title: "Paint", fields: TaskFields(
            projectKey: "WORK", epic: "Launch", milestone: "Beta"))), as: .user)
        _ = try await bed.commands.execute(EditEpic(epic: "Launch", name: "Start"), as: .user)
        let model = await bed.open(.draft(try #require(try await bed.drafts().first)))
        #expect(model.values?.epic?.name == "Start")
        #expect(model.values?.milestone?.name == "Beta")
        #expect(model.leftOut.isEmpty)
    }
}
