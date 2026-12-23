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
