import Foundation

/// The reserved Status Duplicate, which every set of Statuses can have besides those the user sees and changes.
///
/// A Task marked as a duplicate moves there by itself, and nothing else does. It counts as Canceled but is never
/// the Canceled Status a set needs. `TrackerState.statuses(of:)` leaves it out, so every rule about the first, the
/// last or the named Status looks past it. It is stored when the first Task needs it. Its id and everything in it
/// follow from the set, so all devices make the same record.
extension Status {
    public static let duplicateName = "Duplicate"

    /// The Duplicate of the set of a Project, or of the Tasks without one.
    static func duplicate(of projectID: Project.ID?) -> Status {
        // Behind every other Status of the category, whatever the user adds.
        Status(
            id: duplicateID(of: projectID), name: duplicateName, position: 1_000_000, category: .canceled,
            projectID: projectID)
    }

    static func duplicateID(of projectID: Project.ID?) -> Status.ID {
        projectID.map { copyID(of: sharedDuplicateID, in: $0) } ?? sharedDuplicateID
    }

    /// Whether it is the reserved Status of its set.
    public var isDuplicate: Bool { id == Self.duplicateID(of: projectID) }

    static func isDuplicateName(_ name: String) -> Bool {
        name.caseInsensitiveCompare(duplicateName) == .orderedSame
    }

    /// 1 to 6 are the ids of default Statuses.
    // swiftlint:disable:next force_unwrapping
    private static let sharedDuplicateID = UUID(uuidString: "00000000-0000-0000-0000-000000000007")!
}
