import Foundation
import OrganaiserCore

/// A year of heavy use: 2,000 Tasks in ten Projects, 300 Notes of 2 KB and 10,000 changes in the Activity log.
/// The same every time, so that two runs can be compared.
enum Workload {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let (taskCount, noteCount, entryCount) = (2_000, 300, 10_000)

    static let projects = (0..<10).map {
        Project(id: id(1, $0), name: "Project \($0)", key: "P\(letter($0))", createdAt: day(-365))
    }

    static let tasks = (0..<taskCount).map { number in
        let project = number.isMultiple(of: 11) ? nil : projects[number % projects.count]
        let isDone = number.isMultiple(of: 3)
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
