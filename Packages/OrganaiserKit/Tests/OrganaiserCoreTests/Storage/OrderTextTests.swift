import Foundation
@testable import OrganaiserCore
import Testing

/// The place a Task has in the Manual order before it is moved. Every device works it out by itself, and compares it
/// with places that were stored long ago, so it can never change.
struct OrderTextTests {
    @Test(arguments: [
        ("12345678-0000-0000-0000-000000000000", 1_800_000_000.0, 1, "SuFFxZ0y0014PLl"),
        ("FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF", 0.123_4, 238_327, "SOYTZ0CRzzzzzzz"),
        ("00000000-0000-0000-0000-000000000000", -200_000_000_000.0, 0, "000000000000000")
    ])
    func thePlaceOfANewTaskNeverChanges(id: String, created: Double, number: Int, expected: String) throws {
        let id = try #require(UUID(uuidString: id))
        #expect(OrderText.initial(for: Self.task(id, created: created, number: number)) == expected)
    }

    @Test func itIsWhatTheFirstVersionMadeOfAnyTask() {
        for _ in 0..<2_000 {
            let created = Double.random(in: -4e9...6e9), number = Int.random(in: -1...300_000)
            let task = Self.task(UUID(), created: created, number: number)
            #expect(OrderText.initial(for: task) == Self.firstVersion(of: task))
        }
    }

    private static func task(_ id: UUID, created: Double, number: Int) -> Task {
        Task(
            id: id, key: TaskKey(prefix: "T", number: number), title: "Task", statusID: Status.backlog.id,
            createdAt: Date(timeIntervalSince1970: created))
    }

    /// Written for reading, digit by digit: moment, number and id in base 62.
    private static func firstVersion(of task: Task) -> String {
        let alphabet = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz")
        func text(_ value: Int, length: Int) -> String {
            var value = value
            var digits: [Character] = []
            for _ in 0..<length {
                digits.insert(alphabet[value % 62], at: 0)
                value /= 62
            }
            return String(digits)
        }
        let moment = (task.createdAt.timeIntervalSince1970 * 1_000).rounded() + 100_000_000_000_000
        let bytes = task.id.uuid
        let start = [bytes.0, bytes.1, bytes.2, bytes.3].reduce(0) { $0 << 8 | Int($1) }
        return text(Int(min(max(moment, 0), 218_340_105_584_895)), length: 8)
            + text(max(min(task.key.number, 238_327), 0), length: 3) + text((start * 14_776_336) >> 32, length: 4)
    }
}
