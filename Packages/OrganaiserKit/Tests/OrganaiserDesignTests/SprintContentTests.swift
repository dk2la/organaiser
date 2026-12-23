import Foundation
@testable import OrganaiserCore
@testable import OrganaiserDesign
import Testing

/// What the top of a sprint's view says and draws. The sprints start on Monday, 14 December 2026.
struct SprintContentTests {
    private let days = RelativeDays(
        today: Day(year: 2026, month: 12, day: 16), timeZone: .gmt, locale: Locale(identifier: "en_US"))

    private func report(
        _ phase: SprintPhase, weeks: Int = 1, _ numbers: [(Int, Int, Int)], isInPoints: Bool = false
    ) -> SprintReport {
        let start = Day(year: 2026, month: 12, day: 14)
        let values = numbers.map {
            SprintNumbers(scope: $0.0, started: $0.1, completed: $0.2, isInPoints: isInPoints)
        }
        let sprint = Sprint(number: 4, of: UUID(), from: start, to: start.adding(days: weeks * 7 - 1), phase: phase)
        return SprintReport(
            sprint: sprint, isInPoints: isInPoints, numbers: values.last,
            start: phase == .upcoming ? nil : values.first,
            days: phase == .upcoming ? [] : (0..<weeks * 7).map { place in
                SprintDay(
                    day: start.adding(days: place),
                    numbers: values.indices.contains(place + 1) ? values[place + 1] : nil, target: Double(place) / 2)
            })
    }

    @Test func theCurrentSprintIsDrawnUpToNow() throws {
        let content = SprintContent(report(.current, [(4, 0, 0), (6, 2, 0), (6, 1, 2), (8, 2, 3)]), on: days)
        #expect(content.dates == "Dec 14 – Dec 20")
        #expect(content.time == "5 days left")
        let graph = try #require(content.graph)
        #expect(graph.points.map(\.active) == [0, 2, 3, 5])
        #expect(graph.scale == [0, 2, 4, 6, 8])
        #expect(graph.weekends == [5, 6])
        #expect(graph.labels.map(\.text) == ["Dec 14", "15", "16", "17", "18", "19", "20"])
        #expect(graph.sentence(atPoint: nil) == "Now: Scope 8, Started 2, Completed 3, Target 1 Tasks")
        #expect(graph.sentence(atPoint: 2) == "Tue, Dec 15: Scope 6, Started 1, Completed 2, Target 0.5 Tasks")
        #expect(graph.sentence(atPoint: 0) == "Start: Scope 4, Started 0, Completed 0, Target 0 Tasks")
        #expect(graph.sentence(atPoint: 6) == "Sat, Dec 19: Target 2.5 Tasks")
    }

    @Test func aPastSprintTellsWhatBecameOfItsTasks() {
        var past = report(.past, weeks: 2, Array(repeating: (9, 2, 7), count: 15), isInPoints: true)
        past.outcome = SprintOutcomes(completed: 1, canceled: 0, rolledOver: 2, left: 1)
        let content = SprintContent(past, on: days)
        #expect(content.time == nil)
        #expect(content.outcome == "1 Task completed, 2 went on to Sprint 5, 1 left for Backlog")
        #expect(content.graph?.labels.map(\.text) == ["Dec 14", "16", "18", "20", "22", "24", "26"])
        #expect(content.graph?.name(ofPoint: nil) == "At the end")
        #expect(SprintContent(report(.past, []), on: days).message == "This sprint had no Tasks.")
    }

    @Test func anUpcomingSprintIsComparedWithItsCapacity() {
        var upcoming = report(.upcoming, [(14, 0, 0)], isInPoints: true)
        #expect(SprintContent(upcoming, on: days).message?.contains("once a sprint with estimates") == true)
        upcoming.capacity = SprintCapacity(amount: 11, isInPoints: true, basis: [3, 2, 1].map {
            CompletedSprint(number: $0, completed: 11)
        })
        let content = SprintContent(upcoming, on: days).capacity
        #expect(content?.text == "14 of 11 points planned")
        #expect(content?.percent == "127%")
        #expect(content?.warning == "3 points more than usual")
        #expect(content?.basis == "Average of Sprints 1, 2 and 3")
        #expect(content?.fraction == 1)
        upcoming.capacity?.basis.removeLast(2)
        upcoming.capacity?.amount = 0
        #expect(SprintContent(upcoming, on: days).capacity?.basis == "What Sprint 3 completed")
        #expect(SprintContent(upcoming, on: days).capacity?.percent == nil)
    }

    @Test func aSprintWithoutTasksHasNoGraph() {
        let content = SprintContent(report(.current, [(0, 0, 0), (0, 0, 0)]), on: days)
        #expect(content.graph == nil)
        #expect(content.message == "No Tasks in this sprint yet.")
    }

    @Test func theScaleHasFewRoundNumbers() {
        #expect(SprintGraphContent.scale(to: 1) == [0, 1])
        #expect(SprintGraphContent.scale(to: 9) == [0, 2, 4, 6, 8])
        #expect(SprintGraphContent.scale(to: 23) == [0, 5, 10, 15, 20])
        #expect(SprintGraphContent.scale(to: 5_000) == [0, 1_000, 2_000, 3_000, 4_000, 5_000].filter { $0 % 2_000 == 0 })
    }
}
