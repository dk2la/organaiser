import Foundation
import OrganaiserCore
import Testing

/// The properties of the open Task: only what is set is listed, "Add" reaches the rest.
@MainActor
struct TaskPagePropertyTests {
    private let friday = Day(year: 2027, month: 1, day: 15)

    @Test func onlySetPropertiesAreListed() async throws {
        let page = try await TaskPageTestbed()
        #expect(page.model.setProperties == [.status])
        #expect(page.model.addableProperties == [.priority, .labels, .agent, .project, .plannedDate, .deadline])

        await page.model.set(.deadline, to: .day(friday))
        await page.model.set(.priority, to: .priority(.high))

        #expect(page.model.setProperties == [.status, .priority, .deadline])
        #expect(page.model.addableProperties == [.labels, .agent, .project, .plannedDate])
    }

    @Test func eachPropertyIsSavedAtOnceAsAChangeOfItsOwn() async throws {
        let page = try await TaskPageTestbed(projectKey: "ORG")
        let statuses = page.model.statuses
        #expect(statuses.allSatisfy { $0.projectID != nil })

        await page.model.set(.status, to: .status(statuses[2]))
        await page.model.set(.priority, to: .priority(.urgent))
        await page.model.set(.plannedDate, to: .day(friday))
        await page.model.set(.deadline, to: .day(friday.adding(days: 1)))
        await page.model.set(.project, to: .project(nil))

        let task = try await page.stored()
        #expect(task.priority == .urgent)
        #expect(task.plannedDate == friday)
        #expect(task.deadline == friday.adding(days: 1))
        #expect(task.projectID == nil)
        #expect(try await page.changes().count == 5)
    }

    /// The Activity log, the timeline and undo cannot tell the page from the command for the one property.
    @Test func aChangeOnThePageReadsAndIsUndoneLikeTheCommandForTheProperty() async throws {
        let page = try await TaskPageTestbed(projectKey: "ORG"), other = try await TaskPageTestbed(projectKey: "ORG")
        let toDo = page.model.statuses[1], same = other.model.statuses[1]
        let task = other.id.uuidString
        struct Step { let property: EditableProperty, choice: PropertyChoice, command: any Command }
        let steps = [
            Step(property: .status, choice: .status(toDo), command: MoveTask(task: task, statusID: same.id)),
            Step(property: .priority, choice: .priority(.high), command: SetTaskPriority(task: task, priority: .high)),
            Step(property: .priority, choice: .priority(nil), command: SetTaskPriority(task: task, priority: nil)),
            Step(
                property: .plannedDate, choice: .day(friday),
                command: SetTaskPlannedDate(task: task, plannedDate: friday)),
            Step(property: .plannedDate, choice: .day(nil), command: SetTaskPlannedDate(task: task, plannedDate: nil)),
            Step(property: .deadline, choice: .day(friday), command: SetTaskDeadline(task: task, deadline: friday)),
            Step(property: .deadline, choice: .day(nil), command: SetTaskDeadline(task: task, deadline: nil)),
            Step(property: .project, choice: .project(nil), command: MoveTaskToProject(task: task, projectKey: nil))
        ]
        for step in steps {
            let (property, choice, command) = (step.property, step.choice, step.command)
            let before = try await page.stored()
            await page.model.set(property, to: choice)
            _ = try await other.commands.execute(command, as: .user)
            #expect(try await page.commands.lastEntry().summary == other.commands.lastEntry().summary)
            #expect(try await page.timeline() == other.timeline())

            for bed in [page, other] { _ = try await bed.commands.execute(UndoLastChange(), as: .user) }
            #expect(try await page.stored() == before)
            #expect(try await page.commands.lastEntry().summary == other.commands.lastEntry().summary)
            await page.model.refresh()
            await page.model.set(property, to: choice)
            _ = try await other.commands.execute(command, as: .user)
        }
    }

    @Test func aRefusedChangeIsExplainedWithoutThePlaceInACommand() async throws {
        let page = try await TaskPageTestbed()
        let deleted = Status(id: UUID(), name: "Review", position: 9, category: .started)
        await page.model.set(.status, to: .status(deleted))
        #expect(page.model.errorMessage?.hasPrefix("There is no Status with the id") == true)
    }

    @Test func removingAValueTakesThePropertyOffThePage() async throws {
        let page = try await TaskPageTestbed()
        await page.model.set(.deadline, to: .day(friday))
        await page.model.set(.deadline, to: .day(nil))

        #expect(page.model.setProperties == [.status])
        #expect(try await page.stored().deadline == nil)
    }

    @Test func choosingTheSameValueChangesNothing() async throws {
        let page = try await TaskPageTestbed()
        await page.model.set(.status, to: .status(try #require(page.model.details?.status)))
        await page.model.set(.priority, to: .priority(nil))
        #expect(try await page.changes().isEmpty)
    }

    @Test func theStatusMenuOfADuplicateShowsWhereItIsAndLeadsOut() async throws {
        let page = try await TaskPageTestbed(projectKey: "ORG")
        let original = try await page.commands.execute(CreateTask(title: "Original"), as: .user)
        _ = try await page.commands.execute(
            AddRelation(task: page.id.uuidString, kind: .duplicateOf, others: [original.id.uuidString]), as: .user)
        await page.model.refresh()

        page.model.openMenu = .property(.status)
        let entries = try #require(page.model.menuContent).entries
        #expect(entries.map(\.name) == page.model.statuses.map(\.name) + ["Duplicate"])
        #expect(entries.filter(\.isCurrent).map(\.name) == ["Duplicate"])

        await page.model.choose(.status(page.model.statuses[0]))
        #expect(page.model.details?.status == page.model.statuses[0])
        #expect(page.model.details?.relations == [])
        page.model.openMenu = .property(.status)
        #expect(page.model.menuContent?.entries.map(\.name).contains("Duplicate") == false)
    }

    @Test func aTaskMovedToAnotherProjectShowsItsStatuses() async throws {
        let page = try await TaskPageTestbed(projectKey: "ORG")
        let project = try await page.commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        await page.model.refresh()
        #expect(page.model.projects.map(\.key).contains("WORK"))

        await page.model.set(.project, to: .project(project))

        #expect(page.model.project == project)
        #expect(page.model.statuses.allSatisfy { $0.projectID == project.id })
        #expect(page.model.details?.task.key.description == "WORK-1")
        #expect(page.model.earlierKeys == "ORG-1")
    }

    @Test func addLeadsToTheValuesOfTheChosenProperty() async throws {
        let page = try await TaskPageTestbed()
        page.model.openMenu = .add
        let menu = try #require(page.model.menuContent)
        #expect(menu.entries.map(\.name) == [
            "Priority", "Labels", "Agent", "Project", "Planned date", "Deadline", "Subtask", "Relation…",
            "Parent Task…", "Schedule…"
        ])

        menu.text = "dead"
        await page.model.choose(try #require(await menu.chooseHighlighted()))
        #expect(page.model.openMenu == .property(.deadline))
        #expect(page.model.isAtAddControl(.property(.deadline)))

        let dates = try #require(page.model.menuContent)
        dates.text = "tomorrow"
        await page.model.choose(try #require(await dates.chooseHighlighted()))
        #expect(page.model.openMenu == nil)
        #expect(page.model.menuContent == nil)
        #expect(try await page.stored().deadline == friday.adding(days: 1))
        #expect(!page.model.isAtAddControl(.property(.deadline)))
    }

    @Test func theNoteTheTaskCameFromIsShown() async throws {
        let commands = makeCommandLayer()
        let note = try await commands.execute(CreateNote(title: "Meeting", body: "Call Ann"), as: .user)
        let task = try await commands.execute(CreateTask(title: "Call Ann", note: note.id), as: .user)
        let model = TaskPageModel(commands: commands, taskID: task.id)
        await model.refresh()
        #expect(model.details?.note == note)
    }

    @Test func labelsAreSetInOneMenuThatStaysOpen() async throws {
        let bed = try await TaskPageTestbed()
        let bug = try await bed.commands.label("Bug")
        let idea = try await bed.commands.label("Idea")
        await bed.model.refresh()
        #expect(bed.model.addableProperties.contains(.labels))

        bed.model.openMenu = .property(.labels)
        await bed.model.choose(.label(bug, isOn: true))
        await bed.model.choose(.label(idea, isOn: true))
        #expect(bed.model.openMenu == .property(.labels))
        #expect(bed.model.isAtAddControl(.property(.labels)))
        #expect(bed.model.details?.labels == [bug, idea])

        bed.model.openMenu = nil
        bed.model.openMenu = .property(.labels)
        #expect(!bed.model.isAtAddControl(.property(.labels)))
        await bed.model.choose(.label(bug, isOn: false))
        await bed.model.choose(.label(idea, isOn: false))
        #expect(bed.model.setProperties.contains(.labels))
        bed.model.openMenu = nil
        #expect(!bed.model.setProperties.contains(.labels))
    }

    @Test func aLabelIsMadeInTheMenuAndPutOnTheTask() async throws {
        let bed = try await TaskPageTestbed(projectKey: "ORG")
        bed.model.openMenu = .property(.labels)
        let menu = try #require(bed.model.menuContent)
        menu.text = "Bug"
        let choice = try #require(await menu.chooseHighlighted())
        #expect(menu.keepsOpen(after: choice))
        await bed.model.choose(choice)

        #expect(bed.model.details?.labels.map(\.name) == ["Bug"])
        #expect(bed.model.details?.labels.first?.projectID == bed.model.project?.id)
        #expect(bed.model.openMenu == .property(.labels))
        #expect(menu.entries.filter(\.isCurrent).map(\.name) == ["Bug"])
    }

    @Test func anAgentIsSetAndRemoved() async throws {
        let bed = try await TaskPageTestbed()
        try await bed.agentEdits(title: "Buy oat milk")
        await bed.model.set(.agent, to: .agent("Claude"))
        #expect(bed.model.details?.task.agent == "Claude")
        #expect(bed.model.setProperties.contains(.agent))
        await bed.model.set(.agent, to: .agent(nil))
        #expect(bed.model.details?.task.agent == nil)
    }

    @Test func theEpicOfTheProjectIsSetAndRemoved() async throws {
        let bed = try await TaskPageTestbed(projectKey: "ORG")
        #expect(!bed.model.addableProperties.contains(.epic))
        let launch = try await bed.commands.epic("Launch")
        await bed.model.refresh()
        #expect(bed.model.addableProperties.contains(.epic))

        bed.model.openMenu = .property(.epic)
        let menu = try #require(bed.model.menuContent)
        menu.text = "lau"
        await bed.model.choose(try #require(await menu.chooseHighlighted()))
        #expect(bed.model.details?.epic?.id == launch.id)
        #expect(bed.model.setProperties.contains(.epic))
        await bed.model.set(.epic, to: .epic(nil))
        #expect(bed.model.details?.epic == nil)
    }
}
