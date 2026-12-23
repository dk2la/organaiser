import OrganaiserCore
import OrganaiserDesign
import Testing

/// Priority shows as a colored glyph next to the Task key; no priority shows nothing.
struct PriorityMarkTests {
    @Test(arguments: [
        (Priority.urgent, "exclamationmark.square.fill", ColorRole.priorityHigh, "Urgent priority"),
        (Priority.high, "arrow.up", ColorRole.priorityHigh, "High priority"),
        (Priority.medium, "equal", ColorRole.priorityMedium, "Medium priority"),
        (Priority.low, "arrow.down", ColorRole.priorityLow, "Low priority")
    ])
    func eachPriorityHasItsOwnMark(priority: Priority, symbol: String, color: ColorRole, label: String) throws {
        let mark = try #require(PriorityMark(priority))

        #expect(mark == PriorityMark(systemImage: symbol, color: color, accessibilityLabel: label))
    }

    @Test func noPriorityShowsNoMark() {
        #expect(PriorityMark(nil) == nil)
    }
}
