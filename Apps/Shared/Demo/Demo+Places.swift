#if DEBUG
import OrganaiserCore

extension Demo {
    /// Opens the view, the page and the Task that the launch arguments ask for.
    @MainActor
    func openTracker(_ tracker: TrackerModel) async {
        let navigator = tracker.navigator
        if let view = value("view") {
            navigator.show(.tracker)
            await tracker.refresh()
            switch view {
            case "today": tracker.open(.today)
            case "all": tracker.open(.allTasks)
            case "none": tracker.open(.withoutProject)
            case "views": tracker.showsViewList = true
            default:
                tracker.savedViews.first { $0.name == view }.map { tracker.open(.saved($0.id)) }
                tracker.projects.first { $0.key == view }.map { tracker.open(.project($0.id)) }
            }
        }
        await openPage(navigator, tracker)
        if value("layout") == "board" { tracker.options.setLayout(.board) }
        if let key = value("task") { await tracker.openTask(withKey: key) }
    }

    @MainActor
    private func openPage(_ navigator: AppNavigator, _ tracker: TrackerModel) async {
        let parts = (value("page") ?? "").split(separator: ".").map(String.init)
        guard let name = parts.first else { return }
        if let page = SettingsPage(rawValue: name) { return navigator.open(settings: page) }
        await tracker.refresh()
        guard let project = tracker.projects.first(where: { $0.key == parts.last }) else { return }
        navigator.show(.tracker)
        switch name {
        case "epics": navigator.open(.epics(project.id))
        case "epic": tracker.epics.first { $0.projectID == project.id }.map { navigator.open(.epic($0.id)) }
        default: navigator.open(.projectSettings(project.id))
        }
    }
}
#endif
