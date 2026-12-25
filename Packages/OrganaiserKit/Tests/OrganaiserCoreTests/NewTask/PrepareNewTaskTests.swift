import Foundation
import OrganaiserCore
import Testing

/// Making a Task that is being written fit the Tracker data, also after its Project changed.
struct PrepareNewTaskTests {
    private let commands = makeCommandLayer()

    private func prepare(_ fields: TaskFields, subtasks: [NewTask]? = nil) async throws -> NewTaskForm {
        try await commands.execute(PrepareNewTask(NewTask(title: "", fields: fields, subtasks: subtasks)), as: .user)
    }

    private func project(_ name: String, _ key: String) async throws -> Project {
        try await commands.execute(CreateProject(name: name, key: key), as: .user)
    }

    @Test func aTaskWithoutFieldsLandsInTheFirstBacklogStatus() async throws {
        let form = try await prepare(TaskFields())

        #expect(form.status.name == "Backlog")
        #expect(form.statuses == (try await commands.statuses()))
        #expect(form.project == nil)
        #expect(form.dropped.isEmpty)
    }

    @Test func namesAndCategoriesBecomeWhatTheyMeanInTheProject() async throws {
        let work = try await project("Work", "WORK")
        let bug = try await commands.label("Bug", in: "WORK")
        let form = try await prepare(TaskFields(projectKey: "work", category: .started, addLabels: ["bug"]))

        #expect(form.project == work)
        #expect(form.status == (try await commands.status("In Progress", in: "WORK")))
        #expect(form.task.fields.labels == [bug.id.uuidString])
        #expect(form.labels == [bug])
    }

    @Test func statusAndLabelsFollowTheTaskIntoAnotherProject() async throws {
        _ = try await project("Work", "WORK")
        _ = try await project("Home", "HOME")
        let status = try await commands.status("In Progress", in: "WORK")
        let idea = try await commands.label("Idea")
        let bug = try await commands.label("Bug", in: "WORK")
        let homeBug = try await commands.label("bug", in: "HOME")
        let sprint = try await commands.label("Release", in: "WORK")
        let part = NewTask(title: "Part", fields: TaskFields(status: status.id.uuidString))

        let form = try await prepare(
            TaskFields(
                projectKey: "HOME", status: status.id.uuidString,
                labels: [idea, bug, sprint].map(\.id.uuidString)),
            subtasks: [part])

        let expected = try await commands.status("In Progress", in: "HOME")
        #expect(form.status == expected)
        #expect(Set(form.task.fields.labels ?? []) == [idea.id.uuidString, homeBug.id.uuidString])
        #expect(form.dropped == ["labels"])
        #expect(form.task.subtasks?.first?.fields.status == expected.id.uuidString)
    }

    @Test func whatIsGoneIsLeftOutAndNamed() async throws {
        let form = try await prepare(TaskFields(
            projectKey: "GONE", priority: .high, labels: ["Nothing"], parent: UUID().uuidString))

        #expect(form.project == nil)
        #expect(form.parent == nil)
        #expect(form.task.fields.priority == .high)
        #expect(Set(form.dropped) == ["projectKey", "labels", "parent"])
    }

    @Test func aSubtaskShowsWhatItTakesFromItsParent() async throws {
        let work = try await project("Work", "WORK")
        let trip = try await commands.execute(
            CreateTask(title: "Trip", projectKey: "WORK", priority: .high), as: .user)
        let form = try await prepare(TaskFields(parent: "WORK-1"))

        #expect(form.project == work)
        #expect(form.task.fields.priority == .high)
        #expect(form.parent?.id == trip.id)
    }

    @Test func whatIsClearedIsNotTakenFromTheParent() async throws {
        _ = try await project("Work", "WORK")
        _ = try await commands.epic("Launch", in: "WORK")
        _ = try await commands.execute(CreateTasks([NewTask(title: "Trip", fields: TaskFields(
            projectKey: "WORK", priority: .high, epic: "Launch"))]), as: .user)
        let task = NewTask(title: "", fields: TaskFields(parent: "WORK-1"), clear: [.priority, .epic])

        let form = try await commands.execute(PrepareNewTask(task), as: .user)

        #expect(form.task.fields.priority == nil)
        #expect(form.task.fields.epic == nil)
        #expect(form.task.clear == [.priority, .epic])
        #expect(form.dropped.isEmpty)
        #expect(form.project?.key == "WORK")
    }
}
