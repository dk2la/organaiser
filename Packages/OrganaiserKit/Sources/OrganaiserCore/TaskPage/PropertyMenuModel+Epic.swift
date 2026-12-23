/// The menu of epics and milestones.
extension PropertyMenuModel {
    /// The epics, each with its milestones below it.
    /// - Parameter epics: those of the Task's Project. Closed ones are offered only while a Task is in them.
    public static func epic(
        _ epics: [EpicSummary], milestones: [MilestoneSummary] = [], current: EpicSummary?,
        milestone: MilestoneSummary? = nil
    ) -> PropertyMenuModel {
        epic(epics, milestones: milestones, values: [EpicPlace(epic: current?.id, milestone: milestone?.id)])
    }

    /// Where a Task is among the epics of its Project.
    struct EpicPlace: Hashable {
        var epic: Epic.ID?
        var milestone: Milestone.ID?
    }

    static func epic(
        _ epics: [EpicSummary], milestones: [MilestoneSummary], values: Set<EpicPlace>
    ) -> PropertyMenuModel {
        let open = epics.filter { epic in !epic.state.isClosed || values.contains { $0.epic == epic.id } }
        let entries = open.flatMap { epic in
            [Entry(choice: .epic(epic), name: epic.name, isCurrent: values == [EpicPlace(epic: epic.id)])]
                + milestones.filter { $0.epicID == epic.id }.map {
                    Entry(
                        choice: .milestone($0), name: $0.name, detail: epic.name,
                        isCurrent: values == [EpicPlace(epic: epic.id, milestone: $0.id)])
                }
        }
        return PropertyMenuModel(
            title: EditableProperty.epic.name, prompt: AppAction.setEpic.title,
            entries: [Entry(choice: .epic(nil), name: "No epic", isCurrent: values == [EpicPlace()])] + entries)
    }
}
