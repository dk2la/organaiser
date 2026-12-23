import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// What closes by itself in a Project: a Task with its last subtask, and subtasks with their Task. A section for the
/// form of a Project's settings.
struct SubtaskSettingsSection: View {
    let project: Project
    let commands: CommandLayer
    @State private var errorMessage: String?

    var body: some View {
        Section {
            Toggle("Close a Task with its last subtask", isOn: Binding { project.closesParents } set: {
                set(SetProjectSettings(projectKey: project.key, closesParents: $0))
            })
            Toggle("Close subtasks with their Task", isOn: Binding { project.closesSubtasks } set: {
                set(SetProjectSettings(projectKey: project.key, closesSubtasks: $0))
            })
            if let errorMessage {
                Text(errorMessage)
                    .font(TextRole.callout.font)
                    .foregroundStyle(ColorRole.danger.color)
            }
        } header: {
            SectionHeader("Subtasks")
        } footer: {
            Text("What closes by itself is undone together with the change that closed it.")
        }
    }

    /// The Project comes back changed from the screen this section is on.
    private func set(_ command: SetProjectSettings) {
        _Concurrency.Task {
            do {
                _ = try await commands.execute(command, as: .user)
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
