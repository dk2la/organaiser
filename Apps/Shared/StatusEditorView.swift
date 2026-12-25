import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Statuses of a Project, or of the Tasks without a Project, as a sheet. The settings of a Project show its
/// Statuses too (`ProjectSettingsView`).
struct StatusEditorView: View {
    @State private var model: StatusEditorModel
    @Environment(\.dismiss) private var dismiss

    /// `projectID` is the Project to show first; nil for the Tasks without a Project.
    init(commands: CommandLayer, projectID: Project.ID?) {
        _model = State(initialValue: StatusEditorModel(commands: commands, projectID: projectID))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Statuses of", selection: $model.projectID) {
                        Text("Tasks without a Project").tag(Project.ID?.none)
                        ForEach(model.projects) { project in
                            Text("\(project.name) (\(project.key))").tag(Optional(project.id))
                        }
                    }
                } footer: {
                    Text("Each Project has its own Statuses, and so do the Tasks without a Project.")
                }
                StatusSetSection(model: model)
            }
            .formStyle(.grouped)
            .navigationTitle("Statuses")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .savesTypedTexts(of: model)
            .task(id: model.projectID) {
                await model.saveTexts()  // Those of the Project shown until now.
                await model.refresh()
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }
}
