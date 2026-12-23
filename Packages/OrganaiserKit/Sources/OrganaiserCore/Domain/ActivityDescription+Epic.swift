import Foundation

extension RecordChange {
    /// `Reordered Epic “…”` or `Reordered Milestone “…”` when only its place changed.
    var reorderedEpicSummary: String? {
        switch (before, after) {
        case (.epic(var before)?, .epic(let after)?):
            before.manualOrder = after.manualOrder
            return before == after ? TrackerRecord.epic(after).readableName.map { "Reordered \($0)" } : nil
        case (.milestone(var before)?, .milestone(let after)?):
            before.manualOrder = after.manualOrder
            return before == after ? TrackerRecord.milestone(after).readableName.map { "Reordered \($0)" } : nil
        default: return nil
        }
    }

}

extension [RecordChange] {
    /// The epics and milestones that came or went with what they belong to: their Project or epic. That one is told.
    var toldByTheirOwner: Set<TrackerRecordID> {
        let owners = Set(filter { $0.before == nil || $0.after == nil }.compactMap { change -> UUID? in
            let record = change.after ?? change.before
            return record?.project?.id ?? record?.epic?.id
        })
        return Set(compactMap { change in
            guard let record = change.after ?? change.before,
                  let owner = record.epic?.projectID ?? record.milestone?.epicID else { return nil }
            return owners.contains(owner) ? record.id : nil
        })
    }
}
