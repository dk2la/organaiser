#if os(macOS)
import AppKit
#endif
import Foundation
import OrganaiserCore
@testable import OrganaiserDesign
import Testing

/// The values rows and cards show besides dates, and how they make room for the title.
struct TaskItemPropertyTests {
    private func label(_ name: String, _ color: LabelColor = .blue) -> TaskLabel {
        TaskLabel(id: UUID(), name: name, color: color, createdAt: .distantPast)
    }

    @Test func fewLabelsShowTheirNamesAndManyAreCounted() {
        let few = TaskValue.labels([label("Bug", .red), label("Mac")])
        #expect(few.map(\.text) == ["Bug", "Mac"])
        #expect(few.first?.icon == .labels([.red]))

        let many = TaskValue.labels([label("Bug", .red), label("Mac"), label("Sync", .green)])
        #expect(many.map(\.text) == ["3 labels"])
        #expect(many.first?.spoken == "labels Bug, Mac, Sync")
    }

    @Test func aLongNameIsCutButReadOutInFull() {
        let name = "Move everything to the new sync engine"
        let value = TaskValue.named(name, .epic, icon: .symbol("x"), spoken: "epic")
        #expect(value.text == "Move everything to the …")
        #expect(value.text.count == TaskValue.longestName)
        #expect(value.spoken == "epic \(name)")
    }

    #if os(macOS)
    /// A name that is not a symbol draws nothing.
    @Test(arguments: TaskProperty.allCases)
    func everyPropertyHasAnIconThatExists(property: TaskProperty) throws {
        guard case .symbol(let name) = TaskPropertyIcon(.property(property)) else { return }
        #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name)")
    }

    @Test func theBlockedMarkExists() throws {
        let name = try #require(TaskValue.blocked.systemImage)
        #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil)
    }
    #endif

    @Test func aBlockedTaskShowsAnIconAlone() {
        #expect(TaskValue.blocked.text.isEmpty)
        #expect(TaskValue.blocked.spoken == "blocked")
    }

    @Test(arguments: [
        (200.0, 0..<3, 130.0), (130, 0..<3, 130), (129, 1..<3, 80), (40, 2..<3, 30), (29, 3..<3, 0)
    ])
    func aNarrowRowLeavesOutTheFirstValues(room: Double, range: Range<Int>, width: Double) {
        let shown = TrailingValuesLayout.shown([40, 40, 30], in: room, spacing: 10)
        #expect(shown.range == range)
        #expect(Double(shown.width) == width)
    }

    @Test func aHiddenKeyIsNotReadOut() {
        var content = TaskItemContent(
            task: Fixtures.task(), status: Fixtures.toDo, in: Status.defaults, on: Fixtures.calendarDay)
        content.showsKey = false
        #expect(content.sentence == "Design the Proposal review sheet, To Do")
    }
}
