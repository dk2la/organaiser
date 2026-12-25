/// The menu of estimates.
extension PropertyMenuModel {
    /// - Parameter values: those the Project offers. One it no longer offers shows while the Task has it.
    public static func estimate(_ values: [EstimateValue], current: EstimateValue?) -> PropertyMenuModel {
        estimate(values, current: [current])
    }

    /// - Parameter current: those the Tasks have; one is marked only when all have it.
    static func estimate(_ values: [EstimateValue], current: Set<EstimateValue?>) -> PropertyMenuModel {
        let shared = current.count == 1 ? current.first ?? nil : nil
        let isOffered = values.contains { $0.points == shared?.points }
        let all = (values + (isOffered ? [] : [shared].compactMap(\.self))).sorted { $0.points < $1.points }
        return PropertyMenuModel(
            title: EditableProperty.estimate.name, prompt: AppAction.setEstimate.title,
            entries: ([nil] + all.map(Optional.some)).map { value in
                Entry(
                    choice: .estimate(value), name: value?.inWords ?? "No estimate",
                    isCurrent: current.count == 1 && value?.points == shared?.points)
            })
    }
}
