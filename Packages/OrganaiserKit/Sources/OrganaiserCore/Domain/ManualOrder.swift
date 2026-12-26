import Foundation

/// The place of a Task in the user's own order, one order for the whole Tracker.
///
/// The place is a text that sorts by its characters. A Task that was never moved has none stored: its place then
/// follows from when it was created (`OrderText.initial`), so every device gets the same one from the same Task,
/// whenever it arrives, and nothing has to be saved. Moving a Task stores a text between those of its neighbours
/// and changes no other Task.
struct ManualOrder: Hashable, Comparable {
    let text: String
    private let createdAt: Date
    let id: Task.ID

    init(of task: Task) {
        text = task.manualOrder ?? OrderText.initial(for: task)
        createdAt = task.createdAt
        id = task.id
    }

    static func < (lhs: ManualOrder, rhs: ManualOrder) -> Bool {
        if lhs.text != rhs.text { return lhs.text < rhs.text }
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}

/// Makes the texts of `ManualOrder`, numbers in base 62 written as fractions ("0.…"), so there is always one
/// between two others.
///
/// A text starts with a moment in milliseconds (`momentLength` digits) or, between two Tasks, with as few digits
/// as tell them apart. It ends with digits from the id of the Task: two devices that put different Tasks at the
/// same spot while offline still get different texts, so both have the same order and there is room between them.
///
/// Texts are stored, and those of Tasks that were never moved are compared with them: `initial` must never change.
enum OrderText {
    private static let base = 62

    private static let momentLength = 8
    private static let numberLength = 3
    private static let idLength = 4
    /// Puts 1970 in the middle of what the digits can hold, about 3,000 years to either side.
    private static let epochOffset = 100_000_000_000_000
    /// How far a Task goes above the first one: leaves room for others between them.
    private static let stepAboveFirst = 1_000

    /// The place of a Task that was never moved: by creation time, then by the number of its first Task key,
    /// which it keeps as an alias when it gets another one.
    ///
    /// Views ask for it for every Task they show, so it is written straight into a text that is short enough to need no
    /// memory of its own.
    static func initial(for task: Task) -> String {
        let number = min((task.aliases?.first ?? task.key).number, power(numberLength) - 1)
        return text(of: [
            (moment(task.createdAt), momentLength), (max(number, 0), numberLength), (idNumber(task.id), idLength)
        ])
    }

    /// Before every other Task, of which `first` is the first.
    static func before(_ first: String, for id: Task.ID) -> String {
        atMoment(moment(of: first) - stepAboveFirst, for: id)
    }

    /// After every other Task, of which `last` is the last. As if the Task was created `now`, so Tasks created
    /// later come after it.
    static func after(_ last: String, now: Date, for id: Task.ID) -> String {
        atMoment(max(moment(now), moment(of: last) + 1), for: id)
    }

    /// Between two Tasks, of which the first has the lower text.
    ///
    /// Of the two the one with the longer text was most likely put there last, and the next Task goes to the same
    /// spot. So the new text is right next to it: thousands of Tasks at one spot take a few digits, while halving
    /// the room would take one for every six.
    static func between(_ low: String, _ high: String, for id: Task.ID) -> String {
        let lowest = low
        let low = digits(of: low), high = digits(of: high)
        var length = 0
        var room = 0
        repeat {
            room = room * base + digit(high, length) - digit(low, length)
            length += 1
            // Only zeros apart, which no text made here is: then creation time and id decide.
            if room < 0 || room == 0 && length >= max(low.count, high.count) { return lowest }
        } while room < base

        var step = if low.count > high.count { 1 } else if low.count < high.count { room - 1 } else { room / 2 }
        var result = (0..<length).map { digit(low, $0) }
        for index in result.indices.reversed() where step > 0 {
            step += result[index]
            result[index] = step % base
            step /= base
        }
        return text(result) + idDigits(id)
    }

    // MARK: Moments

    private static func atMoment(_ moment: Int, for id: Task.ID) -> String {
        text(max(moment, 0), length: momentLength) + idDigits(id)
    }

    private static func moment(_ date: Date) -> Int {
        let milliseconds = (date.timeIntervalSince1970 * 1_000).rounded() + Double(epochOffset)
        return Int(min(max(milliseconds, 0), Double(power(momentLength) - 1)))
    }

    /// The moment a text starts with, or falls in.
    private static func moment(of text: String) -> Int {
        let digits = digits(of: text)
        return (0..<momentLength).reduce(0) { $0 * base + digit(digits, $1) }
    }

    // MARK: Digits

    /// Digits that sort like the id.
    private static func idDigits(_ id: Task.ID) -> String { text(idNumber(id), length: idLength) }

    private static func idNumber(_ id: Task.ID) -> Int {
        let bytes = id.uuid
        let start = Int(bytes.0) << 24 | Int(bytes.1) << 16 | Int(bytes.2) << 8 | Int(bytes.3)
        return (start * power(idLength)) >> 32
    }

    private static func digits(of text: String) -> [Int] { text.utf8.map(digit) }

    /// The digits are 0–9, A–Z and a–z, in the order of their characters.
    private static func character(_ digit: Int) -> UInt8 {
        UInt8(digit < 10 ? 48 + digit : digit < 36 ? 55 + digit : 61 + digit)
    }

    private static func digit(_ character: UInt8) -> Int {
        switch character {
        case 48...57: Int(character) - 48
        case 65...90: Int(character) - 55
        case 97...122: Int(character) - 61
        default: 0
        }
    }

    private static func digit(_ digits: [Int], _ index: Int) -> Int {
        index < digits.count ? digits[index] : 0
    }

    private static func text(_ digits: [Int]) -> String {
        String(bytes: digits.map(character), encoding: .ascii) ?? ""
    }

    private static func text(_ value: Int, length: Int) -> String { text(of: [(value, length)]) }

    /// The numbers one after the other, each with so many digits.
    private static func text(of numbers: [(value: Int, length: Int)]) -> String {
        let length = numbers.reduce(0) { $0 + $1.length }
        return String(unsafeUninitializedCapacity: length) { buffer in
            var end = 0
            for (value, length) in numbers {
                var value = value
                end += length
                for index in 1...length {
                    buffer[end - index] = character(value % base)
                    value /= base
                }
            }
            return length
        }
    }

    private static func power(_ exponent: Int) -> Int {
        var result = 1
        for _ in 0..<exponent { result *= base }
        return result
    }
}

extension Task {
    /// Whether `other` is this Task at another place in the Manual order and nothing else changed.
    func reorderedOnly(to other: Task) -> Bool {
        guard manualOrder != other.manualOrder else { return false }
        var moved = self
        moved.manualOrder = other.manualOrder
        return moved == other
    }
}
