import CloudKit
import OrganaiserCore

/// What of the file has to be written, for `SyncFileOnDisk`.
extension SyncFile {
    struct Saved {
        /// Which save this file was made from. One that was made from another than the last is written completely.
        var stamp: String
        var details: Details
    }

    /// Everything besides the engine's state that is small, or empty most of the time.
    struct Details: Codable, Equatable {
        var provisional: ProvisionalRecords
        var refused: Set<String>
        var unreadable: Set<TrackerRecordID>
        var hasImportedLocalFile: Bool
        var keptFor: String?
        var broughtBack: Set<String>
        var knownFields: Set<String>
        var edits: [TrackerRecordID: Edit]
    }

    var details: Details {
        Details(
            provisional: provisional, refused: refused, unreadable: unreadable,
            hasImportedLocalFile: hasImportedLocalFile, keptFor: keptFor, broughtBack: broughtBack,
            knownFields: knownFields, edits: edits)
    }

    /// The file as `SyncFileOnDisk` stored it.
    init(
        records: [TrackerRecordID: TrackerRecord], systemFields: [String: Data], unsent: [TrackerRecordID: Bool],
        engineState: CKSyncEngine.State.Serialization?, details: Details, stamp: String
    ) {
        self.records = TrackedValues(records, isSaved: true)
        self.systemFields = TrackedValues(systemFields, isSaved: true)
        self.unsent = TrackedValues(unsent, isSaved: true)
        self.engineState = engineState
        provisional = details.provisional
        refused = details.refused
        unreadable = details.unreadable
        hasImportedLocalFile = details.hasImportedLocalFile
        keptFor = details.keptFor
        broughtBack = details.broughtBack
        // This version stores records without the fields only a newer one knows.
        knownFields = details.knownFields.intersection(CloudKitRecordMapper.knownFields)
        edits = needsRefetch ? details.edits : [:]
        saved = Saved(stamp: stamp, details: details)
        isEngineStateSaved = true
    }

    /// All of it is on disk now.
    mutating func markSaved(as stamp: String) {
        records.markSaved()
        systemFields.markSaved()
        unsent.markSaved()
        isEngineStateSaved = true
        saved = Saved(stamp: stamp, details: details)
    }

    // MARK: JSON

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(records.all, forKey: .records)
        try container.encode(systemFields.all, forKey: .systemFields)
        try container.encodeIfPresent(engineState, forKey: .engineState)
        try container.encode(provisional, forKey: .provisional)
        try container.encode(refused, forKey: .refused)
        try container.encode(unreadable, forKey: .unreadable)
        try container.encode(hasImportedLocalFile, forKey: .hasImportedLocalFile)
        try container.encode(unsent.all, forKey: .unsent)
        try container.encodeIfPresent(keptFor, forKey: .keptFor)
        try container.encode(broughtBack, forKey: .broughtBack)
        try container.encode(knownFields, forKey: .knownFields)
        try container.encode(edits, forKey: .edits)
    }
}
