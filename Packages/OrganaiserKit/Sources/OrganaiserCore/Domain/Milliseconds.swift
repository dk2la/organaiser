import Foundation

/// iCloud stores dates in milliseconds. The Activity log keeps them as they were made, inside its entries, so a date
/// made more precisely is another one there than in the record that came through iCloud.
extension Date {
    /// The nearest millisecond, as iCloud stores it.
    var inMilliseconds: Date {
        Date(timeIntervalSince1970: (timeIntervalSince1970 * 1000).rounded() / 1000)
    }
}

extension TrackerRecord {
    /// Whether both are the same record, apart from what a date loses on its way through iCloud.
    public func isSame(as other: TrackerRecord) -> Bool {
        if self == other { return true }
        guard id == other.id, let mine = json, let theirs = other.json else { return false }
        return Self.isSame(mine, theirs)
    }

    private var json: Any? {
        (try? JSONEncoder().encode(self)).flatMap { try? JSONSerialization.jsonObject(with: $0) }
    }

    /// `JSONEncoder` writes a date as its seconds. No other number in a record has fractions, so the others have to be
    /// equal.
    private static func isSame(_ mine: Any, _ theirs: Any) -> Bool {
        switch (mine, theirs) {
        case (let mine as [String: Any], let theirs as [String: Any]):
            mine.count == theirs.count && mine.allSatisfy { key, value in
                theirs[key].map { isSame(value, $0) } ?? false
            }
        case (let mine as [Any], let theirs as [Any]):
            mine.count == theirs.count && zip(mine, theirs).allSatisfy(isSame)
        case (let mine as NSNumber, let theirs as NSNumber):
            // Shortening and rounding both move a date by less than a millisecond.
            abs(mine.doubleValue - theirs.doubleValue) < 0.001
        default:
            mine as? NSObject == theirs as? NSObject
        }
    }
}
