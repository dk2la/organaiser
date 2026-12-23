import OrganaiserCore

extension TaskValue {
    /// Longer names are cut on rows and cards; VoiceOver reads them in full.
    static let longestName = 24
    /// How many labels show by name; more of them share one value.
    static let mostNamedLabels = 2

    static func labels(_ labels: [TaskLabel]) -> [TaskValue] {
        guard labels.count > mostNamedLabels else {
            return labels.map { named($0.name, .label, icon: .labels([$0.color]), spoken: "label") }
        }
        let names = labels.map(\.name).joined(separator: ", ")
        return [TaskValue(
            kind: .label, text: "\(labels.count) labels", icon: .labels(labels.map(\.color)),
            spoken: "labels \(names)")]
    }

    /// nil when no subtask counts.
    static func subtasks(_ progress: TaskProgress?) -> TaskValue? {
        guard let progress, progress.total > 0 else { return nil }
        let (completed, total) = (progress.completed, progress.total)
        let unit = progress.isInPoints ? "points of subtasks" : total == 1 ? "subtask" : "subtasks"
        return TaskValue(
            kind: .subtasks, text: "\(completed)/\(total)", icon: .progress(Double(completed) / Double(total)),
            spoken: "\(completed) of \(total) \(unit) completed")
    }

    /// An open Task blocks this one. An icon alone, in the shape of a stop sign.
    static let blocked = TaskValue(
        kind: .blocked, text: "", systemImage: "xmark.octagon.fill", color: .trackerBlocked, spoken: "blocked")

    static func day(_ day: Day?, _ kind: Kind, of property: TaskProperty, on days: RelativeDays) -> TaskValue? {
        day.map {
            TaskValue(
                kind: kind, text: days.short($0), icon: TaskPropertyIcon(.property(property)),
                spoken: "\(property == .created ? "created" : "completed") \(days.spoken($0))")
        }
    }

    /// A property whose value is a name, such as an epic.
    /// - Parameter spoken: what VoiceOver says before the name.
    static func named(_ name: String, _ kind: Kind, icon: TaskPropertyIcon, spoken: String) -> TaskValue {
        TaskValue(kind: kind, text: short(name), icon: icon, spoken: "\(spoken) \(name)")
    }

    static func short(_ name: String) -> String {
        name.count > longestName ? name.prefix(longestName - 1) + "…" : name
    }
}
