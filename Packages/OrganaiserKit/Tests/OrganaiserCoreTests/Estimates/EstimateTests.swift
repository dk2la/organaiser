import Foundation
import OrganaiserCore
import Testing

/// Switching estimates on for a Project and setting them on its Tasks.
struct EstimateTests {
    private func project(_ key: String, in bed: SubtaskBed) async throws -> Project {
        try await bed.commands.execute(GetProject(projectKey: key), as: .user).project
    }

    // MARK: The scales

    @Test(arguments: [
        (EstimateScale.exponential, ["1", "2", "4", "8", "16"], ["32", "64"]),
        (.fibonacci, ["1", "2", "3", "5", "8"], ["13", "21"]),
        (.linear, ["1", "2", "3", "4", "5"], ["6", "7"]),
        (.tShirt, ["XS", "S", "M", "L", "XL"], ["XXL", "XXXL"])
    ])
    func aScaleHasFiveValuesTwoMoreWhenExtendedAndAnOptionalZero(
        scale: EstimateScale, values: [String], more: [String]
    ) async throws {
        let bed = try await SubtaskBed()
        try await bed.useEstimates("ORG", scale)
        func names() async throws -> [String]? {
            try await project("ORG", in: bed).estimateSettings?.values.map(\.name)
        }

        #expect(try await names() == values)
        try await bed.settings(SetProjectSettings(projectKey: "ORG", extendsEstimates: true))
        #expect(try await names() == values + more)
        try await bed.settings(SetProjectSettings(projectKey: "ORG", allowsZeroEstimates: true))
        #expect(try await names() == ["0"] + values + more)
    }

    @Test func tShirtSizesCountAsFibonacci() async throws {
        let bed = try await SubtaskBed()
        try await bed.settings(SetProjectSettings(
            projectKey: "ORG", usesEstimates: true, estimateScale: .tShirt, extendsEstimates: true))

        #expect(try await project("ORG", in: bed).estimateSettings?.values.map(\.points) == [1, 2, 3, 5, 8, 13, 21])
    }

    // MARK: Setting

    @Test func anEstimateIsSetChangedClearedAndUndone() async throws {
        let bed = try await SubtaskBed()
        try await bed.useEstimates("ORG", .tShirt)
        try await bed.task("Plan", estimate: 3)
        try await bed.task("Build")
        #expect(try await bed.estimate(of: "ORG-1") == "M")
        #expect(try await bed.estimate(of: "ORG-2") == nil)

        try await bed.update(
            TaskUpdate(task: "ORG-1", clear: [.estimate]), TaskUpdate(task: "ORG-2", fields: TaskFields(estimate: 8)))
        #expect(try await bed.estimate(of: "ORG-1") == nil)
        #expect(try await bed.estimate(of: "ORG-2") == "XL")

        try await bed.undo()
        #expect(try await bed.estimate(of: "ORG-1") == "M")
        #expect(try await bed.estimate(of: "ORG-2") == nil)
    }

    @Test func aNewSubtaskDoesNotTakeTheEstimateOfItsParent() async throws {
        let bed = try await SubtaskBed()
        try await bed.useEstimates()
        try await bed.task("Trip", estimate: 5)
        try await bed.task("Flights", in: nil, parent: "ORG-1")

        #expect(try await bed.estimate(of: "ORG-2") == nil)
    }

    @Test func onlyValuesOfTheScaleAreTaken() async throws {
        let bed = try await SubtaskBed()
        try await bed.useEstimates()
        try await bed.useEstimates("WORK", .tShirt)
        try await bed.task("Plan")
        try await bed.task("Report", in: "WORK")

        #expect(await bed.message { try await bed.estimate("ORG-1", 4) }
            == "updates[0] (ORG-1): 4 is not on the scale of Project ORG. Use one of: 1, 2, 3, 5, 8. "
            + "Nothing was changed.")
        #expect(await bed.message { try await bed.estimate("WORK-1", 0) }
            == "updates[0] (WORK-1): 0 is not on the scale of Project WORK. Use one of: 1 (XS), 2 (S), 3 (M), 5 (L), "
            + "8 (XL). Nothing was changed.")
    }

    @Test func aTaskOfAProjectWithoutEstimatesOrOfNoneCannotGetOne() async throws {
        let bed = try await SubtaskBed()
        try await bed.useEstimates()
        try await bed.task("Report", in: "WORK")

        #expect(await bed.message { try await bed.estimate("WORK-1", 3) } == """
            updates[0] (WORK-1): Project WORK does not use estimates. set_project_settings switches them on. \
            Nothing was changed.
            """)
        #expect(await bed.message { try await bed.task("Milk", in: nil, estimate: 3) } == """
            tasks[0] (Milk): Only Tasks of a Project that uses estimates can have one: give a projectKey too. \
            Nothing was changed.
            """)
        // What counts is the Project the Task is in afterwards.
        try await bed.update(TaskUpdate(task: "WORK-1", fields: TaskFields(projectKey: "ORG", estimate: 3)))
        #expect(try await bed.estimate(of: "ORG-1") == "3")
    }

    // MARK: Changing the settings

    @Test func estimatesAreOffUntilSwitchedOnAndSwitchingThemOffKeepsTheValues() async throws {
        let bed = try await SubtaskBed()
        #expect(try await project("ORG", in: bed).estimateSettings == nil)
        try await bed.useEstimates()
        try await bed.task("Plan", estimate: 5)

        try await bed.settings(SetProjectSettings(projectKey: "ORG", usesEstimates: false))
        let details = try await bed.details("ORG-1")
        #expect(details.estimate == nil)
        #expect(details.estimateSettings == nil)
        #expect(details.task.estimate == nil)
        // Changing the Task meanwhile does not lose the value.
        try await bed.update(TaskUpdate(task: "ORG-1", title: "Plan it"))

        try await bed.settings(SetProjectSettings(projectKey: "ORG", usesEstimates: true))
        #expect(try await bed.estimate(of: "ORG-1") == "5")
    }

    @Test func anotherScaleKeepsThePointsAlsoThoseItDoesNotHave() async throws {
        let bed = try await SubtaskBed()
        try await bed.useEstimates("ORG", .exponential)
        try await bed.task("Plan", estimate: 2)
        try await bed.task("Build", estimate: 4)

        try await bed.useEstimates("ORG", .tShirt)

        #expect(try await bed.estimate(of: "ORG-1") == "S")
        #expect(try await bed.estimate(of: "ORG-2") == "4")
        #expect(try await bed.view().points == 6)
        // The value it has is no mistake, another one that is not on the scale is.
        try await bed.estimate("ORG-2", 4)
        #expect(await bed.message { try await bed.estimate("ORG-1", 4) } != nil)
    }

    @Test func aTaskThatMovesTakesItsPointsAlong() async throws {
        let bed = try await SubtaskBed()
        try await bed.useEstimates()
        try await bed.useEstimates("WORK", .tShirt)
        try await bed.run(CreateProject(name: "Home", key: "HOME"))
        try await bed.task("Plan", estimate: 3)

        try await bed.run(MoveTaskToProject(task: "ORG-1", projectKey: "WORK"))
        #expect(try await bed.estimate(of: "WORK-1") == "M")
        try await bed.run(MoveTaskToProject(task: "WORK-1", projectKey: "HOME"))
        #expect(try await bed.estimate(of: "HOME-1") == nil)
        try await bed.run(MoveTaskToProject(task: "HOME-1", projectKey: "ORG"))
        #expect(try await bed.estimate(of: "ORG-1") == "3")
    }

    // MARK: No trace

    @Test func noResultHasTheHiddenEstimateOfATask() async throws {
        let bed = try await SubtaskBed()
        try await bed.useEstimates()
        let note = try await bed.run(CreateNote(title: "Ideas"))
        try await bed.create(NewTask(title: "Plan", note: note.id, fields: TaskFields(
            projectKey: "ORG", plannedDate: .december(20), estimate: 5)))
        try await bed.settings(SetProjectSettings(projectKey: "ORG", usesEstimates: false))

        let edited = try await bed.run(EditTask(task: "ORG-1", title: "Plan it", description: nil))
        let updated = try await bed.run(UpdateTasks([TaskUpdate(task: "ORG-1", title: "Plan")]))
        let found = try await bed.run(SearchTasks(text: "Plan"))
        let planned = try await bed.run(ListPlannedTasks(from: .december(1)))
        let ofNote = try await bed.run(GetNote(note: note.id))
        let ofProject = try await bed.run(GetProject(projectKey: "ORG"))
        let view = try await bed.view()

        let tasks = [edited] + updated + found.map(\.task) + planned.flatMap(\.tasks) + ofNote.tasks + ofProject.tasks
            + view.groups.flatMap(\.tasks)
        #expect(tasks.count == 7)
        #expect(tasks.allSatisfy { $0.estimate == nil })
        #expect(view.points == nil)
        #expect(!view.usesEstimates)
    }

    // MARK: Timeline and drafts

    @Test func theTimelineTellsEstimatesAsTheyWereCalledThen() async throws {
        let bed = try await SubtaskBed()
        try await bed.useEstimates("ORG", .tShirt)
        try await bed.task("Plan")
        try await bed.estimate("ORG-1", 3)
        try await bed.useEstimates("ORG", .fibonacci)
        try await bed.estimate("ORG-1", 5)
        try await bed.run(MoveTaskToProject(task: "ORG-1", projectKey: "WORK"))
        // Nobody can see that this removes a value.
        try await bed.update(TaskUpdate(task: "WORK-1", clear: [.estimate]))

        #expect(try await bed.details("WORK-1").timeline.items.map(\.text) == [
            "Created the Task", "Set the estimate to M", "Changed the estimate from 3 to 5",
            "Moved to Project “Work” as WORK-1"
        ])
        #expect(try await bed.commands.execute(ListActivityLog(), as: .user).map(\.summary).contains(
            "Changed the settings of Project ORG “Org”"))
    }

    @Test func aDraftKeepsItsEstimateAndDropsItWhereThereAreNone() async throws {
        let bed = try await SubtaskBed()
        try await bed.useEstimates()
        let task = NewTask(title: "Plan", fields: TaskFields(projectKey: "ORG", estimate: 5))
        let draft = try await bed.run(SaveDraft(task))
        #expect(draft?.task.fields.estimate == 5)

        try await bed.settings(SetProjectSettings(projectKey: "ORG", usesEstimates: false))

        let later = try #require(try await bed.run(ListDrafts()).first)
        #expect(later.dropped == ["estimate"])
    }
}
