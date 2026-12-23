import Foundation
@testable import OrganaiserCore
import Testing

/// A Task follows its issue, and what the user changed stays until the same thing changes on GitHub.
struct GitHubIssueFollowingTests {
    /// WORK-4 follows issue 7.
    private func bed(_ issue: (GitHubBed) throws -> GitHubIssue = { try $0.issue(7) }) async throws -> GitHubBed {
        let bed = try await GitHubBed.withIssues()
        await bed.set(try issue(bed))
        try await bed.sync()
        return bed
    }

    private func move(_ bed: GitHubBed, to status: String) async throws {
        try await bed.run(UpdateTasks([TaskUpdate(task: "WORK-4", fields: TaskFields(status: status))]))
    }

    private func category(_ bed: GitHubBed, _ task: String = "WORK-4") async throws -> StatusCategory {
        try await bed.details(task).status.category
    }

    // MARK: Texts

    @Test func titleAndDescriptionFollow() async throws {
        let bed = try await bed { try $0.issue(7, "Bug", body: "Text") }
        await bed.set(try bed.issue(7, "Login fails", minute: 5))

        #expect(try await bed.sync().changedTasks == 1)

        let task = try await bed.details("WORK-4").task
        #expect(task.title == "Login fails")
        #expect(task.description == nil)
        #expect(try await bed.log().first?.actor == .automatic(rule: .gitHub))
    }

    @Test func anEditHereStaysUntilTheSameFieldChangesOnGitHubAndCanBeBroughtBack() async throws {
        let bed = try await bed { try $0.issue(7, "Bug", body: "Text") }
        try await bed.run(EditTask(task: "WORK-4", title: "My title", description: "My text"))

        await bed.set(try bed.issue(7, "Login fails", body: "Text", minute: 5))
        try await bed.sync()
        #expect(try await bed.details("WORK-4").task.title == "Login fails")
        #expect(try await bed.details("WORK-4").task.description == "My text")

        try await bed.undoLast()
        await bed.set(try bed.issue(7, "Login fails", body: "Text", comments: 0, minute: 6))
        try await bed.sync()
        #expect(try await bed.details("WORK-4").task.title == "My title")
    }

    @Test func whatOnlyTheTaskHasIsLeftAlone() async throws {
        let bed = try await bed()
        let own = TaskFields(priority: .high, plannedDate: Day("2027-02-01"))
        try await bed.run(UpdateTasks([TaskUpdate(task: "WORK-4", fields: own)]))
        await bed.set(try bed.issue(7, "Login fails", minute: 5))
        try await bed.sync()
        let task = try await bed.details("WORK-4").task
        #expect(task.priority == .high)
        #expect(task.plannedDate == Day("2027-02-01"))
    }

    @Test func aTaskInAnotherProjectStillFollows() async throws {
        let bed = try await bed()
        try await bed.run(CreateProject(name: "Home", key: "HOME"))
        try await bed.run(MoveTaskToProject(task: "WORK-4", projectKey: "HOME"))
        await bed.set(try bed.issue(7, "Login fails", state: .completed, labels: ["ui"], minute: 5))
        try await bed.sync()
        let details = try await bed.details("HOME-1")
        #expect(details.task.title == "Login fails")
        #expect(details.status.category == .completed)
        #expect(details.labels.map(\.name) == ["ui"])
        #expect(try await bed.taken() == ["HOME-1 Login fails"])
    }

    // MARK: Status

    @Test func closingAndReopeningFollowsAndGoesBackToTheStatusItHad() async throws {
        let bed = try await bed()
        try await move(bed, to: "In Progress")
        await bed.set(try bed.issue(7, state: .completed, minute: 5))
        try await bed.sync()
        #expect(try await category(bed) == .completed)
        #expect(try await bed.details("WORK-4").task.doneAt == GitHubBed.start + 300)

        await bed.set(try bed.issue(7, minute: 9))
        try await bed.sync()
        #expect(try await bed.details("WORK-4").status.name == "In Progress")
        #expect(try await bed.details("WORK-4").task.doneAt == nil)
    }

    @Test func aTaskClosedHereIsNotReopenedByNewsThatAreNotAboutIt() async throws {
        let bed = try await bed()
        try await move(bed, to: "Done")
        await bed.set(try bed.issue(7, "Login fails", minute: 5))
        try await bed.sync()
        #expect(try await category(bed) == .completed)
        // Canceled here, completed there: closed is closed.
        try await move(bed, to: "Canceled")
        await bed.set(try bed.issue(7, "Login fails", state: .completed, minute: 6))
        try await bed.sync()
        #expect(try await category(bed) == .canceled)
        // GitHub reopens it.
        await bed.set(try bed.issue(7, "Login fails", minute: 7))
        try await bed.sync()
        #expect(try await category(bed) == .backlog)
    }

    @Test func aTaskReopenedHereStaysOpen() async throws {
        let bed = try await bed()
        await bed.set(try bed.issue(7, state: .completed, minute: 5))
        try await bed.sync()
        try await move(bed, to: "In Progress")
        await bed.set(try bed.issue(7, "Login fails", state: .completed, minute: 6))
        try await bed.sync()
        #expect(try await category(bed) == .started)
    }

    @Test func anotherReasonForClosingMovesTheTask() async throws {
        let bed = try await bed()
        await bed.set(try bed.issue(7, state: .completed, minute: 5))
        try await bed.sync()
        await bed.set(try bed.issue(7, state: .notPlanned, minute: 6))
        try await bed.sync()
        #expect(try await category(bed) == .canceled)
    }

    @Test func aDuplicateStaysOne() async throws {
        let bed = try await bed()
        try await bed.run(AddRelation(task: "WORK-4", kind: .duplicateOf, others: ["WORK-1"]))
        await bed.set(try bed.issue(7, state: .completed, minute: 5))
        try await bed.sync()
        let details = try await bed.details("WORK-4")
        #expect(details.status.isDuplicate)
        #expect(details.relations.count == 1)
    }

    @Test func subtasksCloseWithTheTaskWhereTheProjectSaysSo() async throws {
        let bed = try await bed()
        try await bed.run(SetProjectSettings(projectKey: "WORK", closesSubtasks: true))
        try await bed.run(UpdateTasks([TaskUpdate(task: "WORK-1", fields: TaskFields(parent: "WORK-4"))]))
        await bed.set(try bed.issue(7, state: .completed, minute: 5))
        try await bed.sync()
        #expect(try await category(bed, "WORK-1") == .completed)
    }

    @Test func theTimelineSaysWhatHappenedOnGitHub() async throws {
        let bed = try await bed()
        await bed.set(try bed.issue(7, state: .completed, minute: 5))
        try await bed.sync()
        let texts = try await bed.details("WORK-4").timeline.items.map(\.text)
        #expect(texts.first?.contains("ollows issue #7 “Bug” on GitHub") == true)
        #expect(texts.last?.contains("ssue #7 “Bug” was closed as completed on GitHub") == true)

        try await move(bed, to: "In Progress")
        await bed.set(try bed.issue(7, minute: 6))
        try await bed.sync()
        #expect(try await bed.log().first?.summary == "Issue #7 “Bug” was reopened on GitHub (Task WORK-4)")
        await #expect(throws: CommandError.self) { try await bed.undoLast() }
    }

    // MARK: Labels

    @Test func labelsFollowAndTheUsersOwnStay() async throws {
        let bed = try await bed { try $0.issue(7, labels: ["bug", "ui"]) }
        try await bed.run(CreateLabel(name: "Mine"))
        let own = TaskFields(addLabels: ["Mine"], removeLabels: ["ui"])
        try await bed.run(UpdateTasks([TaskUpdate(task: "WORK-4", fields: own)]))

        await bed.set(try bed.issue(7, labels: ["ui", "docs"], minute: 5))
        try await bed.sync()

        #expect(try await bed.details("WORK-4").labels.map(\.name) == ["docs", "Mine"])
    }

    @Test func aLabelThatIsHereAlreadyIsUsedAndARenamedOneStaysTheSame() async throws {
        let bed = try await GitHubBed.withIssues()
        try await bed.run(CreateLabel(name: "Bug", color: .green))
        await bed.set(try bed.issue(7, labels: ["bug", "ui"]))
        try await bed.sync()
        #expect(try await bed.details("WORK-4").labels.map(\.name) == ["Bug", "ui"])
        #expect(try await bed.details("WORK-4").labels.first?.color == .green)

        try await bed.run(EditLabel(label: "ui", name: "Design", projectKey: "WORK"))
        await bed.set(try bed.issue(7, labels: ["bug", "ui"]), try bed.issue(8, labels: ["UI"], made: 5, minute: 5))
        try await bed.sync()
        #expect(try await bed.details("WORK-5").labels.map(\.name) == ["Design"])
        #expect(try await bed.commands.execute(ListLabels(projectKey: "WORK"), as: .user).count == 2)
    }

    // MARK: Sub-issues

    @Test func subIssuesBecomeSubtasksWhicheverComesFirst() async throws {
        let bed = try await GitHubBed.withIssues()
        let parent = GitHubIssuePlace(GitHubBed.repository, number: 9)
        // Without a parent here it is a Task like any other.
        await bed.set(try bed.issue(7, "Child", parent: parent))
        try await bed.sync()
        #expect(try await bed.details("WORK-4").parent == nil)

        await bed.set(try bed.issue(7, "Child", parent: parent), try bed.issue(9, "Parent", made: 5, minute: 5))
        try await bed.sync()
        #expect(try await bed.details("WORK-4").parent?.title == "Parent")

        // GitHub does not count this as an update of the issue.
        await bed.set(try bed.issue(7, "Child"), try bed.issue(9, "Parent", made: 5, minute: 5))
        try await bed.sync()
        #expect(try await bed.details("WORK-4").parent == nil)
    }

    @Test func aParentCanBeInAnotherRepository() async throws {
        let bed = try await GitHubBed.withIssues()
        let site = GitHubRepository(owner: "dk2la", name: "site")
        try await bed.run(CreateProject(name: "Site", key: "SITE"))
        try await bed.run(ConnectRepository(projectKey: "SITE", repository: site.description))
        try await bed.switchIssues(true, project: "SITE", repository: site.description)
        await bed.set([try bed.issue(1, "Epic", repository: site)], in: site)
        let otherSpelling = GitHubRepository(owner: "DK2LA", name: "Site")
        await bed.set(try bed.issue(7, parent: GitHubIssuePlace(otherSpelling, number: 1)))
        try await bed.sync()
        #expect(try await bed.details("WORK-4").parent?.key.description == "SITE-1")
    }

    @Test func aParentTheUserChoseStaysUntilGitHubChangesIt() async throws {
        let bed = try await bed()
        try await bed.run(UpdateTasks([TaskUpdate(task: "WORK-4", fields: TaskFields(parent: "WORK-1"))]))
        await bed.set(try bed.issue(7, "Renamed", minute: 5))
        try await bed.sync()
        #expect(try await bed.details("WORK-4").parent?.title == "One")

        let parent = GitHubIssuePlace(GitHubBed.repository, number: 9)
        await bed.set(
            try bed.issue(7, "Renamed", parent: parent, minute: 5), try bed.issue(9, "Parent", made: 6, minute: 6))
        try await bed.sync()
        #expect(try await bed.details("WORK-4").parent?.title == "Parent")
    }

    @Test func aSubIssueNeverMakesALoop() async throws {
        let bed = try await bed()
        await bed.set(try bed.issue(7), try bed.issue(9, "Parent", made: 5, minute: 5))
        try await bed.sync()
        try await bed.run(UpdateTasks([TaskUpdate(task: "WORK-5", fields: TaskFields(parent: "WORK-4"))]))
        await bed.set(
            try bed.issue(7, parent: GitHubIssuePlace(GitHubBed.repository, number: 9), minute: 6),
            try bed.issue(9, "Parent", made: 5, minute: 5))
        try await bed.sync()
        #expect(try await bed.details("WORK-4").parent == nil)
        #expect(try await bed.details("WORK-5").parent?.title == "Bug")
    }

    // MARK: Comments

    private func set(_ bed: GitHubBed, _ comments: [GitHubComment], minute: Double) async throws {
        await bed.set(try bed.issue(7, comments: comments.count, minute: minute))
        await bed.gitHub.set(comments, on: 7, in: GitHubBed.repository)
    }

    private func texts(_ bed: GitHubBed) async throws -> [String] {
        try await bed.commands.execute(ListComments(task: "WORK-4"), as: .user).map(\.text)
    }

    @Test func commentsFollow() async throws {
        let bed = try await bed()
        try await bed.run(CreateComment(task: "WORK-4", text: "Mine"))
        try await set(bed, [try bed.comment(1, "First"), try bed.comment(2, "Second", by: nil)], minute: 5)
        try await bed.sync()
        #expect(try await Set(texts(bed)) == ["First", "Second", "Mine"])
        let item = try #require(try await bed.details("WORK-4").timeline.items.first { $0.text == "First" })
        #expect(item.gitHubAuthor == "octocat")
        #expect(item.actor == .automatic(rule: .gitHub))
        #expect(item.time == GitHubBed.start + 60)
        #expect(item.editedAt == nil)

        try await set(bed, [try bed.comment(1, "First, edited", minute: 6)], minute: 6)
        try await bed.sync()
        #expect(try await Set(texts(bed)) == ["First, edited", "Mine"])
    }

    @Test func aCommentDeletedOrEditedHereStaysSoUntilGitHubChangesIt() async throws {
        let bed = try await bed()
        try await set(bed, [try bed.comment(1, "First"), try bed.comment(2, "Second")], minute: 5)
        try await bed.sync()
        let comments = try await bed.commands.execute(ListComments(task: "WORK-4"), as: .user)
        let first = try #require(comments.first { $0.text == "First" })
        let second = try #require(comments.first { $0.text == "Second" })
        try await bed.run(DeleteComment(comment: first.id))
        try await bed.run(EditComment(comment: second.id, text: "Mine"))

        try await set(bed, [try bed.comment(1, "First, edited", minute: 6), try bed.comment(2, "Second")], minute: 6)
        try await bed.sync()
        #expect(try await texts(bed) == ["Mine"])

        try await set(bed, [try bed.comment(2, "Second, edited", minute: 7)], minute: 7)
        try await bed.sync()
        #expect(try await texts(bed) == ["Second, edited"])
    }
}
