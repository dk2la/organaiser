import Foundation
import OrganaiserCore
import Testing

/// A view query as it is stored in a record that syncs between versions of the app.
struct ViewQueryCodingTests {
    @Test func aQueryIsTheSameAfterStoringIt() throws {
        let query = ViewQuery(
            filter: TaskFilter(
                match: .any,
                conditions: [TaskCondition(.priority, .isOneOf, ["high"]), TaskCondition(.deadline, .hasNone)],
                groups: [TaskFilter(conditions: [TaskCondition(.text, .includesAll, ["milk"])])]),
            grouping: .project, subgrouping: .status, ordering: .updated, closed: .month, showsEmptyGroups: true)

        #expect(try JSONDecoder().decode(ViewQuery.self, from: JSONEncoder().encode(query)) == query)
        #expect(try JSONDecoder().decode(ViewQuery.self, from: Data("{}".utf8)) == ViewQuery())
        // A new option that is left out of the sample, or not stored, fails here.
        let options = Mirror(reflecting: query).children.filter { $0.label != "unknownFields" }
        let stored = try JSONSerialization.jsonObject(with: JSONEncoder().encode(query)) as? [String: Any]
        #expect(Set(options.compactMap(\.label)) == stored.map { Set($0.keys) })
    }

    @Test func settingsAreTheSameAfterStoringThem() throws {
        var settings = ViewSettings(query: ViewQuery(grouping: .priority), layout: .board)
        settings.set(.taskKey, isShown: false)
        settings.set(try #require(VisibleProperty(.created)), isShown: true)

        #expect(try JSONDecoder().decode(ViewSettings.self, from: JSONEncoder().encode(settings)) == settings)
        #expect(try JSONDecoder().decode(ViewSettings.self, from: Data("{}".utf8)) == ViewSettings())
    }

    /// An older version changes what it knows and stores the rest as it was.
    @Test func changingSettingsFromALaterVersionKeepsWhatIsUnknown() throws {
        let later = #"""
            {"density":{"rows":[1,2.5,null,true]},"hiddenProperties":["mood"],"layout":"timeline",\#
            "query":{"grouping":"priority","snoozed":false},"shownProperties":["smell"]}
            """#
        var settings = try JSONDecoder().decode(ViewSettings.self, from: Data(later.utf8))
        settings.query.ordering = Choice(.created)
        settings.set(.taskKey, isShown: false)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys

        #expect(String(bytes: try encoder.encode(settings), encoding: .utf8) == #"""
            {"density":{"rows":[1,2.5,null,true]},"hiddenProperties":["mood","taskKey"],"layout":"timeline",\#
            "query":{"grouping":"priority","ordering":"created","snoozed":false},"shownProperties":["smell"]}
            """#)
    }

    @Test func rowsShowTheirDefaultPropertiesUntilTheUserChooses() throws {
        var settings = ViewSettings()
        #expect(VisibleProperty.allCases.filter(settings.shows).map(\.name)
            == ["Task key", "Status", "Priority", "Label", "Epic", "Milestone", "Sprint", "Estimate", "Deadline",
                "Planned date", "Agent", "Blocked", "Subtasks"])
        #expect(VisibleProperty.allCases.filter { !settings.shows($0) }.map(\.name)
            == ["Project", "Parent", "Created", "Completed"])

        settings.set(.taskKey, isShown: false)
        #expect(!settings.shows(.taskKey))

        settings.set(.taskKey, isShown: true)
        #expect(settings == ViewSettings())
    }

    /// A query from a later version keeps what this version does not know, so that storing it again loses nothing;
    /// showing it says what is unknown instead of showing the wrong Tasks.
    @Test(arguments: [
        (#"{"grouping":"mood"}"#, "grouping"),
        (#"{"grouping":"priority","subgrouping":"mood"}"#, "subgrouping"),
        (#"{"ordering":"mood"}"#, "ordering"),
        (#"{"closed":"decade"}"#, "closed"),
        (#"{"filter":{"match":"most"}}"#, "filter"),
        (#"{"filter":{"conditions":[{"operator":"is","property":"mood","values":["good"]}]}}"#, "filter"),
        (#"{"filter":{"groups":[{"conditions":[{"operator":"like","property":"priority"}]}]}}"#, "filter")
    ])
    func aQueryFromALaterVersionIsKeptButNotGuessed(json: String, field: String) async throws {
        let query = try JSONDecoder().decode(ViewQuery.self, from: Data(json.utf8))
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys

        let stored = String(bytes: try encoder.encode(query), encoding: .utf8)
        let error = await #expect(throws: CommandError.self) { try await ViewTestbed().view(query) }

        #expect(stored == json)
        guard case .validation(field, let message) = error else {
            Issue.record("Expected an error about \(field), got \(String(describing: error))")
            return
        }
        #expect(message.contains("Use one of: "))
    }
}
