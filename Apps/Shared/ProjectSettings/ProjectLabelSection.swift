import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The labels that only the Tasks of the Project can have. `LabelEditorView` has the shared ones too.
struct ProjectLabelSection: View {
    @State private var labels: LabelListModel
    private let project: Project

    init(project: Project, model: ProjectSettingsModel) {
        self.project = project
        _labels = State(initialValue: LabelListModel(commands: model.commands, projectID: project.id))
    }

    var body: some View {
        Section {
            if let message = labels.errorMessage {
                SettingsErrorMessage(message) { labels.errorMessage = nil }
            }
            ForEach(labels.groups.first { $0.id == project.id }?.labels ?? []) { LabelRow(label: $0, model: labels) }
            NewLabelRow(model: labels)
            if let label = labels.deleted { DeletedLabelRow(label: label, model: labels) }
        } header: {
            Text("Labels")
        } footer: {
            Text("Only for the Tasks of this Project. The labels for all Projects are in the Tracker's More menu.")
        }
        .savesTypedTexts(of: labels)
        .task { await labels.follow() }
    }
}
