import Foundation
import OrganaiserCore
import Testing

/// Editing the filter of a view as sentences, one part at a time.
@MainActor
struct ViewOptionsModelTests {
    private let bed = ViewTestbed()

    private func model(
        _ filter: TaskFilter?, base: TaskFilter? = nil
    ) async -> ViewOptionsModel {
        let model = ViewOptionsModel(
            commands: bed.commands, base: base, settings: ViewSettings(query: ViewQuery(filter: filter)))
        await model.load()
        return model
    }

    private func model(_ conditions: TaskCondition...) async -> ViewOptionsModel {
        await model(TaskFilter(conditions: conditions))
    }

    private func texts(_ model: ViewOptionsModel) -> [String] { model.conditions.map(\.text) }

    private func operators(_ model: ViewOptionsModel) throws -> [String] {
        model.operators(for: try #require(model.conditions.first).id).map(\.name)
    }

    // MARK: Wording

    @Test(arguments: [
        (TaskCondition(.priority, .isOneOf, ["urgent"]), "Priority is Urgent"),
        (TaskCondition(.priority, .isOneOf, ["urgent", "high"]), "Priority is any of Urgent, High"),
        (TaskCondition(.priority, .isNot, ["low"]), "Priority is not Low"),
        (TaskCondition(.statusCategory, .isNot, ["completed", "canceled"]),
         "Status category is not any of Completed, Canceled"),
        (TaskCondition(.priority, .hasNone), "Priority is not set"),
        (TaskCondition(.deadline, .hasAny), "Deadline is set"),
        (TaskCondition(.deadline, .before, ["today"]), "Deadline is before Today"),
        (TaskCondition(.plannedDate, .isOneOf, ["thisWeek"]), "Planned date is This week"),
        (TaskCondition(.plannedDate, .after, ["2026-12-18"]), "Planned date is after Fri, Dec 18"),
        (TaskCondition(.created, .isOneOf, ["2027-01-01"]), "Created is Fri, Jan 1, 2027"),
        // A fixed day keeps its date, because it does not move like the relative "Today".
        (TaskCondition(.deadline, .isOneOf, ["2026-12-14"]), "Deadline is Mon, Dec 14"),
        (TaskCondition(.text, .includesAny, ["milk"]), "Text includes “milk”"),
        (TaskCondition(.text, .includesAll, ["milk", "eggs"]), "Text includes all of “milk”, “eggs”"),
        (TaskCondition(.text, .includesNone, ["milk"]), "Text does not include “milk”")
    ])
    func aConditionReadsAsASentence(condition: TaskCondition, text: String) async {
        #expect(texts(await model(condition)) == [text])
    }

    @Test func recordsAreNamedEvenWhenTheyAreInTrashOrGone() async throws {
        let work = try await bed.project("Work", "WORK")
        let status = try await bed.commands.status("Backlog", in: "WORK")
        let model = await model(
            TaskCondition(.project, .isOneOf, [work.id.uuidString]),
            TaskCondition(.status, .isOneOf, [status.id.uuidString]),
            TaskCondition(.status, .isOneOf, ["backlog"]))
        #expect(texts(model) == ["Project is Work", "Status is Backlog (Work)", "Status is Backlog"])

        _ = try await bed.commands.execute(DeleteProject(projectKey: "WORK"), as: .user)
        await model.load()
        #expect(texts(model).first == "Project is Work (In Trash)")

        _ = try await bed.commands.execute(EmptyTrash(), as: .user)
        await model.load()
        #expect(texts(model).first == "Project is Unknown Project")
        #expect(model.conditions.first?.values.first?.isMissing == true)
        // The filter still works, and is not changed: the record can come back.
        #expect(model.settings.query.filter?.conditions?.first?.values == [work.id.uuidString])
        #expect(try await bed.view(model.query).groups.allSatisfy(\.tasks.isEmpty))
    }

    // MARK: Adding and removing

    @Test func aConditionHasNoEffectUntilItHasAValue() async throws {
        let model = await model(nil)

        let id = try #require(model.addCondition(on: .priority))
        #expect(model.conditions.map(\.isIncomplete) == [true])
        #expect(model.settings.query.filter == nil)

        model.toggle("urgent", for: id)
        model.toggle("high", for: id)
        #expect(texts(model) == ["Priority is any of Urgent, High"])
        #expect(model.settings.query.filter
            == TaskFilter(conditions: [TaskCondition(.priority, .isOneOf, ["urgent", "high"])]))

        model.toggle("urgent", for: id)
        model.toggle("high", for: id)
        #expect(model.settings.query.filter == nil)
        #expect(model.conditions.count == 1)
        model.finishEditing()
        #expect(model.conditions.isEmpty)
    }

    @Test func addingAPropertyAgainGoesOnWithItsCondition() async throws {
        let model = await model(
            TaskCondition(.priority, .isOneOf, ["urgent"]), TaskCondition(.text, .includesAny, ["a"]))
        let ids = model.conditions.map(\.id)

        #expect(model.addCondition(on: .priority) == ids[0])
        // A second word narrows the view, so it is a condition of its own.
        #expect(model.addCondition(on: .text) != ids[1])
    }

    @Test func removingAndClearingLeaveWhatTheViewStartsWith() async throws {
        _ = try await bed.project("Organaiser", "ORG")
        let base = TaskFilter.project("ORG")
        let model = await model(
            TaskFilter(match: .any, conditions: [
                TaskCondition(.priority, .hasAny), TaskCondition(.deadline, .hasAny)
            ]),
            base: base)
        let first = try #require(model.conditions.first)
        #expect(texts(model) == ["Priority is set", "Deadline is set"])

        model.removeCondition(first.id)
        #expect(texts(model) == ["Deadline is set"])
        #expect(model.match == .any)

        model.clearFilter()
        #expect(!model.hasFilter)
        #expect(model.match == .all)
        #expect(model.settings == ViewSettings())
        #expect(model.query.filter == base)
    }

    @Test func conditionsMatchAllOrAny() async throws {
        try await bed.task("Urgent", priority: .urgent)
        try await bed.task("Due", deadline: .december(14))
        let model = await model(
            TaskCondition(.priority, .isOneOf, ["urgent"]), TaskCondition(.deadline, .isOneOf, ["today"]))
        #expect(try await bed.view(model.query).groups.allSatisfy(\.tasks.isEmpty))

        model.setMatch(.any)
        #expect(model.match == .any)
        #expect(try await bed.view(model.query).count == 2)
    }

    // MARK: Editing a part

    @Test func operatorsFitThePropertyAndTheNumberOfValues() async throws {
        #expect(try operators(await model(TaskCondition(.priority, .isOneOf, ["low"])))
            == ["is", "is not", "is not set", "is set"])
        #expect(try operators(await model(TaskCondition(.status, .isNot, ["Done", "Canceled"])))
            == ["is any of", "is not any of"])
        #expect(try operators(await model(TaskCondition(.created, .before, ["today"])))
            == ["is", "is not", "is before", "is after"])
        #expect(try operators(await model(TaskCondition(.text, .includesAny, ["a"])))
            == ["includes", "does not include"])
        #expect(try operators(await model(TaskCondition(.text, .includesAll, ["a"])))
            == ["includes", "does not include"])
        #expect(try operators(await model(TaskCondition(.text, .includesAny, ["a", "b"])))
            == ["includes any of", "includes all of", "includes none of"])
    }

    @Test func theOperatorDecidesHowManyValuesCount() async throws {
        let model = await model(TaskCondition(.deadline, .isOneOf, ["today", "tomorrow"]))
        let id = try #require(model.conditions.first).id

        model.setOperator(.before, for: id)
        #expect(texts(model) == ["Deadline is before Today"])
        #expect(try await bed.view(model.query).groups.allSatisfy(\.tasks.isEmpty))
        // Going back while still editing brings the other values back.
        model.setOperator(.isNot, for: id)
        #expect(texts(model) == ["Deadline is not any of Today, Tomorrow"])
        model.setOperator(.hasNone, for: id)
        #expect(model.settings.query.filter == TaskFilter(conditions: [TaskCondition(.deadline, .hasNone)]))

        model.finishEditing()
        model.setOperator(.isOneOf, for: id)
        #expect(model.conditions.first?.isIncomplete == true)
        // An operator the property does not have is ignored.
        model.setOperator(.includesAny, for: id)
        #expect(texts(model) == ["Deadline is"])
    }

    @Test func choosingAValueReplacesTheOnlyOneAndEndsNotSet() async throws {
        let model = await model(TaskCondition(.deadline, .before, ["today"]), TaskCondition(.priority, .hasNone))
        let ids = model.conditions.map(\.id)

        model.toggle("tomorrow", for: ids[0])
        model.toggle("low", for: ids[1])

        #expect(texts(model) == ["Deadline is before Tomorrow", "Priority is Low"])
    }

    @Test func aNewPropertyKeepsWhatFitsIt() async throws {
        let model = await model(
            TaskCondition(.deadline, .before, ["today"]), TaskCondition(.priority, .isNot, ["low"]),
            TaskCondition(.plannedDate, .hasNone))
        let ids = model.conditions.map(\.id)

        model.setProperty(.plannedDate, for: ids[0])
        model.setProperty(.text, for: ids[1])
        model.setProperty(.status, for: ids[2])

        #expect(texts(model) == ["Planned date is before Today", "Text does not include", "Status is"])
        #expect(model.conditions.map(\.isIncomplete) == [false, true, true])
    }

    @Test func removingOneStatusFromANameKeepsTheOthers() async throws {
        _ = try await bed.project("Organaiser", "ORG")
        let own = try await bed.commands.status("Backlog", in: "ORG")
        let model = await model(TaskCondition(.status, .isOneOf, ["Backlog", "Done"]))

        model.toggle(own.id.uuidString, for: try #require(model.conditions.first).id)

        #expect(texts(model) == ["Status is any of Backlog (No Project), Done"])
    }

    // MARK: What the bar cannot edit

    @Test func groupsFromAnAgentAreShownAndKept() async throws {
        let group = TaskFilter(
            match: .any,
            conditions: [TaskCondition(.project, .hasNone)],
            groups: [TaskFilter(conditions: [
                TaskCondition(.priority, .isOneOf, ["low"]), TaskCondition(.deadline, .before, ["today"])
            ])])
        let model = await model(TaskFilter(conditions: [TaskCondition(.priority, .hasAny)], groups: [group]))
        #expect(model.conditionGroups.map(\.text)
            == ["Project is not set or (Priority is Low and Deadline is before Today)"])

        model.removeCondition(try #require(model.conditions.first).id)
        #expect(model.settings.query.filter == TaskFilter(groups: [group]))

        model.removeGroup(try #require(model.conditionGroups.first).id)
        #expect(model.settings.query.filter == nil)
    }

    @Test func aConditionFromALaterVersionIsShownAndKept() async throws {
        let json = #"{"conditions":[{"property":"mood","operator":"is","values":["good"]}],"match":"most"}"#
        let filter = try JSONDecoder().decode(TaskFilter.self, from: Data(json.utf8))
        let model = await model(filter)
        #expect(texts(model) == ["mood is good"])
        #expect(model.match == nil)
        #expect(model.operators(for: try #require(model.conditions.first).id).isEmpty)

        let added = try #require(model.addCondition(on: .priority))
        model.toggle("low", for: added)
        model.finishEditing()

        #expect(model.settings.query.filter?.conditions?.first == filter.conditions?.first)
        #expect(model.settings.query.filter?.match == filter.match)
    }

    @Test func otherSettingsReplaceTheConditions() async {
        let model = await model(TaskCondition(.priority, .hasAny))

        model.show(ViewSettings(query: ViewQuery(filter: TaskFilter(conditions: [TaskCondition(.deadline, .hasAny)]))))

        #expect(texts(model) == ["Deadline is set"])
    }
}
