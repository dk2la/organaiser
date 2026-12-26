@testable import OrganaiserCore
import Testing

/// The dialog for a new Project: its suggested Project key, and what creating does.
@MainActor
struct NewProjectModelTests {
    private let screen = TaskActionsTestbed()
    private var actions: TaskActionsModel { screen.actions }

    private func dialog() async throws -> NewProjectModel {
        actions.startNewProject()
        await actions.settle()
        return try #require(actions.newProject)
    }

    @Test(arguments: [
        ("Organaiser", "ORG"), ("organaiser app", "OA"), ("Ремонт квартиры", "RK"), ("Щука", "SUK"),
        ("Ёлка и подъезд", "EIP"), ("Personal life of the family", "PLOT"), ("Élan", "ELA"), ("Дом 2", "DOM"),
        ("", ""), ("  ", ""), ("7", ""), ("A", ""), ("T", "")
    ])
    func theKeyIsSuggestedFromTheName(name: String, key: String) {
        #expect(ProjectKeySuggestion.key(for: name, avoiding: []) == key)
    }

    @Test func aSuggestedKeyIsAlwaysFreeAndAllowed() throws {
        var used: Set<String> = []
        for _ in 0..<20 {
            let key = ProjectKeySuggestion.key(for: "Ремонт квартиры", avoiding: used)
            #expect(try Project.validKey(key) == key)
            #expect(used.insert(key).inserted)
        }
        #expect(ProjectKeySuggestion.key(for: "Organaiser", avoiding: ["ORG", "ORGA"]) == "ORGAN")
        #expect(ProjectKeySuggestion.key(for: "Ремонт квартиры", avoiding: ["RK"]) == "RKV")
    }

    @Test func theKeyFollowsTheNameUntilTheUserWritesOne() async throws {
        _ = try await screen.bed.project("Organizer", "ORG")
        await screen.tracker.refresh()
        let dialog = try await dialog()
        #expect(dialog.note == "Tasks will be named KEY-1")
        dialog.name = "Organaiser"
        #expect(dialog.key == "ORGA")
        #expect(dialog.note == "Tasks will be named ORGA-1")
        dialog.key = "app"
        #expect(dialog.key == "APP")
        dialog.name = "Something else"
        #expect(dialog.key == "APP")
    }

    @Test func aTakenKeyIsSaidBeforeCreatingAlsoFromTrash() async throws {
        let old = try await screen.bed.project("Old", "OLD")
        _ = try await screen.bed.commands.execute(DeleteProject(projectKey: old.key), as: .user)
        await screen.tracker.refresh()
        let dialog = try await dialog()
        dialog.name = "Older"
        #expect(dialog.key == "OLDE")
        dialog.key = "OLD"
        #expect(dialog.hasProblem)
        #expect(dialog.note == "OLD is already used")
        dialog.create()
        await actions.settle()
        #expect(actions.overlay == .newProject)
        #expect(screen.tracker.projects.isEmpty)
    }

    @Test func aKeyThatIsNotAllowedStaysToBeChanged() async throws {
        let dialog = try await dialog()
        dialog.create()  // Nothing is written yet.
        #expect(!dialog.hasProblem)
        dialog.name = "Home"
        dialog.key = "H0"
        dialog.create()
        await actions.settle()
        #expect(actions.newProject === dialog)
        #expect(dialog.note.contains("letters A–Z"))
        dialog.key = "HO"
        #expect(!dialog.hasProblem)
    }

    @Test func theNewProjectIsShownAndCanBeUndone() async throws {
        screen.navigator.show(.calendar)
        let first = try await dialog()
        first.name = "Home"
        first.create()
        first.create()  // Return pressed twice.
        await actions.settle()
        let home = try #require(screen.tracker.projects.first)
        #expect(screen.tracker.projects.count == 1)
        #expect(actions.overlay == nil)
        #expect(screen.navigator.selectedArea == .notes)
        #expect(screen.navigator.noteProject == home.id)
        #expect(actions.notice == "Project created")

        await screen.press(.us("z", [.command]))
        #expect(screen.tracker.projects.isEmpty)
        #expect(screen.navigator.noteProject == nil)

        screen.navigator.show(.tracker)
        let second = try await dialog()
        second.name = "Work"
        second.create()
        await actions.settle()
        #expect(screen.navigator.selectedArea == .tracker)
        #expect(screen.tracker.view == .project(try #require(screen.tracker.projects.first).id))
    }
}
