import OrganaiserCore
import SwiftUI

/// What closes by itself in a Project: a Task with its last subtask, and subtasks with their Task.
struct ProjectSubtaskSection: View {
    let project: Project
    let model: ProjectSettingsModel

    var body: some View {
        Section {
            Toggle("Close a Task with its last subtask", isOn: setting(\.closesParents, \.closesParents))
            Toggle("Close subtasks with their Task", isOn: setting(\.closesSubtasks, \.closesSubtasks))
        } header: {
            Text("Subtasks")
        } footer: {
            Text("What closes by itself is undone together with the change that closed it.")
        }
    }

    private func setting(
        _ current: KeyPath<Project, Bool>, _ change: WritableKeyPath<SetProjectSettings, Bool?>
    ) -> Binding<Bool> {
        Binding {
            project[keyPath: current]
        } set: { new in
            _Concurrency.Task { await model.change { $0[keyPath: change] = new } }
        }
    }
}
