import Foundation
import OrganaiserCore
import Testing

/// What the Tracker shows, read from the model the way the screen does.
@MainActor
struct TrackerModelTests {
    private let bed = ViewTestbed()
    private let tracker: TrackerModel

    init() {
        tracker = TrackerModel(commands: bed.commands)
    }

    @Test func aFreshStartOpensTodayAsAList() async throws {
        try await bed.task("Renew passport", deadline: .december(13))
        try await bed.task("Some day")
        await tracker.refresh()
        #expect(tracker.view == .today)
        #expect(tracker.outline == ["Overdue: Renew passport"])
    }
    @Test func eachViewShowsItsTasks() async throws {
        let work = try await bed.project("Work", "WORK")
        try await bed.task("Write report", in: "WORK")
        try await bed.task("Buy milk")
        #expect(await outline(of: .allTasks) == ["Backlog: Write report, Buy milk"])
        #expect(await outline(of: .withoutProject) == ["Backlog: Buy milk"])
        #expect(await outline(of: .project(work.id)) == ["Backlog: Write report"])
        #expect(tracker.projects == [work])
    }

    @Test func aListStartsWithWhatIsUnderWayAndABoardFollowsTheWork() async throws {
        for category in StatusCategory.allCases where category != .canceled {
            try await bed.task(category.name, category: category)
        }
        #expect(await outline(of: .withoutProject)
            == ["In Progress: Started", "To Do: Unstarted", "Backlog: Backlog", "Done: Completed"])
        tracker.switchLayout()
        await tracker.refresh()
        #expect(tracker.outline == [
            "Backlog: Backlog", "To Do: Unstarted", "In Progress: Started", "Done: Completed", "Canceled: "
        ])
    }

    @Test func theOptionsOfTheViewDecideWhatItShows() async throws {
        try await bed.task("Low", priority: .low)
        try await bed.task("Urgent", priority: .urgent)
        tracker.open(.allTasks)
        let before = tracker.request
        let priority = try #require(tracker.options.groupings.first { $0.name == "Priority" })
        tracker.options.select(grouping: priority)
        #expect(tracker.request != before)
        await tracker.refresh()
        #expect(tracker.outline == ["Urgent: Urgent", "Low: Low"])
    }

    @Test func theSidebarCountsTodayInEveryView() async throws {
        try await bed.task("Call the bank", planned: .december(14))
        try await bed.task("Some day")
        await tracker.refresh()
        #expect(tracker.todayCount == 1)
        try await bed.task("Pay rent", deadline: .december(14))
        _ = await outline(of: .allTasks)
        #expect(tracker.todayCount == 2)
    }

    @Test func todayMovesWithTheDay() async throws {
        try await bed.task("Pack", planned: .december(15))
        await tracker.refresh()
        #expect(tracker.outline.isEmpty)
        bed.clock.advance(by: 24 * 60 * 60)
        await tracker.refresh()
        #expect(tracker.outline == ["Planned for today: Pack"])
    }

    @Test func changesMadeElsewhereShowUpByThemselves() async throws {
        await tracker.refresh()
        let following = _Concurrency.Task { await tracker.followUpdates() }
        defer { following.cancel() }
        try await _Concurrency.Task.sleep(for: .milliseconds(50))
        try await bed.task("From an Agent", planned: .december(14))
        for _ in 0..<100 where tracker.outline.isEmpty {
            try await _Concurrency.Task.sleep(for: .milliseconds(20))
        }
        #expect(tracker.outline == ["Planned for today: From an Agent"])
    }

    @Test func aMessageTakesThePlaceOfAnEmptyListButNotOfABoardThatTakesTasks() async {
        #expect(!tracker.showsEmptyState)  // Not loaded yet.
        for view in [TrackerViewID.today, .allTasks] {
            _ = await outline(of: view)
            #expect(tracker.showsEmptyState)
            tracker.switchLayout()
            await tracker.refresh()
            #expect(tracker.showsEmptyState == (view == .today))
        }
    }

    // MARK: Keeping the place

    @Test func eachViewKeepsItsLayoutAndScrollPosition() async {
        tracker.open(.allTasks)
        tracker.switchLayout()
        tracker.rememberScroll(300, of: tracker.place)
        tracker.rememberScroll(120, of: tracker.place, column: "status:1")

        tracker.open(.today)
        #expect(tracker.place.layout == .list)
        #expect(tracker.scrollOffset() == 0)

        tracker.open(.allTasks)
        #expect(tracker.place.layout == .board)
        #expect(tracker.scrollOffset() == 300)
        #expect(tracker.scrollOffset(ofColumn: "status:1") == 120)
        tracker.switchLayout()
        #expect(tracker.scrollOffset() == 0)
    }

    @Test func aViewShownBeforeIsThereAtOnce() async throws {
        try await bed.task("Buy milk")
        _ = await outline(of: .allTasks)
        tracker.open(.today)
        tracker.open(.allTasks)
        #expect(tracker.outline == ["Backlog: Buy milk"])
    }

    @Test func openingAViewClosesTheTaskAndTheSearch() {
        let task = UUID()
        tracker.navigator.open(task: task)
        #expect(tracker.navigator.openTask == task)
        tracker.search.text = "milk"
        tracker.open(.allTasks)
        #expect(tracker.navigator.openTask == nil)
        #expect(!tracker.search.isSearching)
    }

    @Test func aProjectStaysOpenWhenItsKeyChangesAndTodayOpensWhenItIsDeleted() async throws {
        let work = try await bed.project("Work", "WORK")
        _ = await outline(of: .project(work.id))
        _ = try await bed.commands.execute(ChangeProjectKey(projectKey: "WORK", newKey: "JOB"), as: .user)
        await tracker.refresh()
        #expect(tracker.view == .project(work.id))
        _ = try await bed.commands.execute(DeleteProject(projectKey: "JOB"), as: .user)
        await tracker.refresh()
        #expect(tracker.view == .today)
    }

    // MARK: Opening a Task by its key

    @Test func aTaskOpensByItsKeyOrAnEarlierOne() async throws {
        let id = try await bed.task("Buy milk")
        await tracker.openTask(withKey: " t-1 ")
        #expect(tracker.navigator.openTask?.uuidString == id)
        await tracker.openTask(withKey: "T-9")
        #expect(tracker.errorMessage == "No Task has the key “T-9”.")
    }

    private func outline(of view: TrackerViewID) async -> [String] {
        tracker.open(view)
        await tracker.refresh()
        return tracker.outline
    }
}

extension TrackerModel {
    /// The name of each shown group with the titles of its Tasks.
    var outline: [String] {
        groups.map { "\($0.name): " + $0.tasks.map(\.title).joined(separator: ", ") }
    }
}
