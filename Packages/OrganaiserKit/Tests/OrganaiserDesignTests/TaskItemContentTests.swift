import OrganaiserCore
import OrganaiserDesign
import Testing

/// What a row or card of the Tracker shows: only the properties that are set, without captions.
struct TaskItemContentTests {
    @Test func aFullTaskShowsItsPropertiesInOrder() {
        let task = Fixtures.task(priority: .high, deadline: Fixtures.today, plannedDate: Fixtures.day(1))

        let content = content(task, Fixtures.toDo)

        #expect(content.key == "ORG-12")
        #expect(content.title == "Design the Proposal review sheet")
        #expect(content.priority == .high)
        #expect(content.status?.shape == .circle)
        #expect(content.values.map(\.kind) == [.planned, .deadline])
        #expect(content.values.map(\.text) == ["Tomorrow", "Today"])
    }

    @Test func aBareTaskShowsOnlyKeyStatusAndTitle() {
        let content = content(Fixtures.task(), Fixtures.backlog)

        #expect(content.priority == nil)
        #expect(content.values.isEmpty)
    }

    @Test(arguments: [Fixtures.done, Fixtures.canceled])
    func aClosedTaskShowsNoColoredMark(status: Status) {
        let task = Fixtures.task(deadline: Fixtures.day(-2), plannedDate: Fixtures.today)

        let content = content(task, status)

        #expect(content.values.map(\.color) == [.trackerTextSecondary])
    }

    @Test func valuesOfLaterKindsTakeTheirPlaceBeforeTheDates() {
        let estimate = TaskValue(kind: .estimate, text: "3", systemImage: "triangle", spoken: "estimate 3")
        var content = content(Fixtures.task(deadline: Fixtures.today, plannedDate: Fixtures.today), Fixtures.toDo)

        content.add(estimate)

        #expect(content.values.map(\.kind) == [.estimate, .planned, .deadline])
    }

    @Test func aFoundTaskShowsItsEarlierKeys() {
        var task = Fixtures.task(deadline: Fixtures.today)
        task.aliases = [TaskKey(prefix: "T", number: 3)]
        let found = TaskSearchResult(task: task, status: Fixtures.toDo, project: nil)

        let content = TaskItemContent(found, on: Fixtures.calendarDay)

        #expect(content.key == "ORG-12")
        #expect(content.status == StatusMark(Fixtures.toDo, in: [Fixtures.toDo]))
        #expect(content.values.map(\.kind) == [.earlierKeys, .deadline])
        #expect(content.values.first?.text == "was T-3")
    }

    @Test func aFoundTaskWithoutEarlierKeysShowsNone() {
        let found = TaskSearchResult(task: Fixtures.task(), status: Fixtures.toDo, project: nil)

        #expect(TaskItemContent(found, on: Fixtures.calendarDay).values.isEmpty)
    }

    @Test func voiceOverReadsTheTaskAsOneSentence() {
        let task = Fixtures.task(priority: .high, deadline: Fixtures.day(-1), plannedDate: Fixtures.today)

        #expect(content(task, Fixtures.toDo).sentence == """
            Design the Proposal review sheet, ORG-12, To Do, high priority, planned for today, \
            overdue, deadline yesterday
            """)
        #expect(content(Fixtures.task(), Fixtures.backlog).sentence
            == "Design the Proposal review sheet, ORG-12, Backlog")
    }

    private func content(_ task: OrganaiserCore.Task, _ status: Status) -> TaskItemContent {
        TaskItemContent(task: task, status: status, in: Status.defaults, on: Fixtures.calendarDay)
    }
}
