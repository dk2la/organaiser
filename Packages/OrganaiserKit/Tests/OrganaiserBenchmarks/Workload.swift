import Foundation
@testable import OrganaiserCore

/// A year of heavy use: 2,000 Tasks in ten Projects, two of which work in sprints, with labels, epics and estimates,
/// 300 Notes of 2 KB, 10,000 changes in the Activity log and 400 Events.
/// The same every time, so that two runs can be compared.
enum Workload {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let (taskCount, noteCount, entryCount) = (2_000, 300, 10_000)

    static let projects = (0..<10).map {
        Project(
            id: id(1, $0), name: "Project \($0)", key: "P\(letter($0))", createdAt: day(-365),
            usesEstimates: $0 == 0)
    }

    static let labels = (0..<8).map { number in
        TaskLabel(
            id: id(5, number), name: "Label \(words(number, 1)) \(number)", color: .red,
            projectID: number < 5 ? nil : projects[number - 5].id, createdAt: day(-365))
    }

    static let epics = (0..<6).map { number in
        Epic(
            id: id(6, number), name: "Epic \(words(number, 2))", projectID: projects[number % 3].id,
            manualOrder: "S\(number)", createdAt: day(-300))
    }

    /// Two weeks each, for ten months.
    static let sprintPlans = projects.prefix(2).map { project in
        SprintPlan(projectID: project.id, rhythms: [SprintRhythm(
            firstNumber: 1, firstDay: Day(containing: day(-300), in: .gmt), weeks: 2, cooldownWeeks: 0,
            timeZone: "GMT")])
    }

    static let events = (0..<400).map { number in
        Event(
            ref: EventRef(eventID: "event \(number)", occurrenceDate: nil), calendarID: "home",
            title: "Event \(words(number, 3))", start: day(Double(number - 80)),
            end: day(Double(number - 80) + 0.05), isAllDay: false)
    }

    static let tasks = (0..<taskCount).map { number in
        let project = number.isMultiple(of: 11) ? nil : projects[number % projects.count]
        let isDone = number.isMultiple(of: 3)
        let place = projects.firstIndex { $0.id == project?.id } ?? projects.count
        return Task(
            id: id(2, number), key: TaskKey(prefix: project?.key ?? "T", number: number + 1),
            title: "Task \(number) about \(words(number, 4))",
            statusID: Status.defaults[isDone ? 3 : number % 3].id,
            createdAt: day(-300 + Double(number) / 10),
            doneAt: isDone ? day(-Double(number % 60)) : nil,
            projectID: project?.id, description: words(number, 30),
            priority: [nil, .low, .medium, .high][number % 4],
            deadline: number.isMultiple(of: 5) ? Day(containing: day(Double(number % 40 - 10)), in: .gmt) : nil,
            plannedDate: number.isMultiple(of: 7) ? Day(containing: day(Double(number % 20)), in: .gmt) : nil,
            labelIDs: number.isMultiple(of: 4) ? [labels[number / 4 % 5].id] : nil,
            epicID: place < 3 && number % 4 < 2 ? epics[place + number % 4 * 3].id : nil,
            estimate: place == 0 ? [1, 2, 3, 5, 8][number / 10 % 5] : nil,
            sprintID: place < 2 ? Sprint.id(1 + number / 10 % 22, of: projects[place].id) : nil,
            parentID: number % 10 == 9 ? id(2, number - 9) : nil)
    }

    static let notes = (0..<noteCount).map { number in
        Note(
            id: id(3, number), title: "Note \(number) \(words(number, 3))", body: words(number, 300),
            projectID: number.isMultiple(of: 2) ? projects[number % projects.count].id : nil,
            createdAt: day(-Double(number)))
    }

    static let records: [TrackerRecord] = {
        let entries = (0..<entryCount).map { number -> ActivityEntry in
            let isNote = number.isMultiple(of: 10)
            let change: RecordChange
            if isNote {
                let after = notes[number / 10 % noteCount]
                var before = after
                before.body += " Something that was taken out."
                change = RecordChange(before: .note(before), after: .note(after))
            } else {
                let after = tasks[number % taskCount]
                var before = after
                before.title = "Earlier \(number)"
                change = RecordChange(before: .task(before), after: .task(after))
            }
            return ActivityEntry(
                id: id(4, number), time: day(-200 + Double(number) / 50), actor: .user,
                commandName: isNote ? "write_note" : "edit_task", arguments: #"{"task":"T-1","title":"Something"}"#,
                changes: [change])
        }
        let relations = stride(from: 0, to: 400, by: 2).map {
            Relation(.blocks, from: tasks[$0].id, to: tasks[$0 + 1].id)
        }
        var records = Status.defaults.map(TrackerRecord.status) + projects.map(TrackerRecord.project)
        records += labels.map(TrackerRecord.label) + epics.map(TrackerRecord.epic)
        records += sprintPlans.map(TrackerRecord.sprintPlan)
        records += tasks.map(TrackerRecord.task) + notes.map(TrackerRecord.note)
        return records + relations.map(TrackerRecord.relation) + entries.map(TrackerRecord.activityEntry)
    }()

    static func day(_ offset: Double) -> Date { now.addingTimeInterval((offset * 86_400).rounded()) }

    private static func id(_ kind: Int, _ number: Int) -> UUID {
        // swiftlint:disable:next force_unwrapping
        UUID(uuidString: String(format: "%08X-0000-4000-8000-%012X", kind, number))!
    }

    private static func letter(_ number: Int) -> Character { Array("ABCDEFGHIJ")[number] }

    private static let vocabulary = """
        sync engine kitchen worktop release notes calendar meeting design review budget travel photos router coffee \
        поездка ремонт заметка встреча résumé naïve window sill invoice deadline sprint estimate draft
        """.split(separator: " ")

    private static func words(_ seed: Int, _ count: Int) -> String {
        (0..<count).map { vocabulary[(seed &* 31 &+ $0 &* 17) % vocabulary.count] }.joined(separator: " ")
    }
}
