import OrganaiserCore
import SwiftUI

/// What closes by itself in a Project: a Task with its last subtask, and subtasks with their Task.
struct ProjectSubtaskSection: View {
    let model: ProjectSettingsModel

    var body: some View {
        Section {
            Toggle("Close a Task with its last subtask", isOn: model.setting(\.closesParents, \.closesParents))
            Toggle("Close subtasks with their Task", isOn: model.setting(\.closesSubtasks, \.closesSubtasks))
        } header: {
            Text("Subtasks")
        } footer: {
            Text("What closes by itself is undone together with the change that closed it.")
        }
    }
}
