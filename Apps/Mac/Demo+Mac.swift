#if DEBUG
import AppKit
import OrganaiserCore

extension Demo {
    /// Opens the window at the place and size the launch arguments ask for.
    @MainActor
    func show(_ navigator: AppNavigator, _ tracker: TrackerModel) async {
        if let appearance = value("appearance") {
            NSApp.appearance = NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua)
        }
        let size = (value("window") ?? "1200x800").split(separator: "x").compactMap { Double($0) }
        if size.count == 2, let window = NSApp.windows.first(where: \.canBecomeMain) {
            window.setContentSize(NSSize(width: size[0], height: size[1]))
            window.center()
        }
        if let area { navigator.show(area) }
        if let view = value("view") {
            navigator.show(.tracker)
            await tracker.refresh()
            switch view {
            case "today": tracker.open(.today)
            case "all": tracker.open(.allTasks)
            case "none": tracker.open(.withoutProject)
            default:
                tracker.savedViews.first { $0.name == view }.map { tracker.open(.saved($0.id)) }
                tracker.projects.first { $0.key == view }.map { tracker.open(.project($0.id)) }
            }
        }
        if value("layout") == "board" { tracker.options.setLayout(.board) }
        if let key = value("task") { await tracker.openTask(withKey: key) }
    }
}
#endif
