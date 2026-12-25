import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The settings of one Project. Every change applies at once.
///
/// Each part is a section view of its own that takes the Project, and the model to change it with
/// (`model.change { $0.usesEstimates = true }`, or `model.run(_:)` for another command). To add a part, write such a
/// view and give it its place in `sections(of:)`.
struct ProjectSettingsView: View {
    @State private var model: ProjectSettingsModel
    // Here and not in their sections, which can be scrolled away.
    @State private var statuses: StatusEditorModel
    @State private var labels: LabelListModel
    private let close: () -> Void

    /// `close` leaves the screen once the Project was moved to Trash.
    init(commands: CommandLayer, projectID: Project.ID, close: @escaping () -> Void) {
        self.close = close
        _model = State(initialValue: ProjectSettingsModel(commands: commands, projectID: projectID))
        _statuses = State(initialValue: StatusEditorModel(commands: commands, projectID: projectID))
        _labels = State(initialValue: LabelListModel(commands: commands, projectID: projectID))
    }

    var body: some View {
        content
            .navigationTitle(model.project.map { "\($0.name) Settings" } ?? "Project Settings")
            .savesTypedTexts(of: model)
            .savesTypedTexts(of: statuses)
            .savesTypedTexts(of: labels)
            .task { await model.follow() }
            .task { await statuses.follow() }
            .task { await labels.follow() }
    }

    @ViewBuilder private var content: some View {
        if let project = model.project {
            Form {
                if let message = model.errorMessage {
                    Section { SettingsErrorMessage(message) { model.errorMessage = nil } }
                }
                sections(of: project)
            }
            .formStyle(.grouped)
            #if os(macOS)
            // Lines stay short in a wide window; the page still scrolls from anywhere.
            .contentMargins(.horizontal, margin, for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            #endif
        } else if model.isGone {
            ContentUnavailableView("This Project no longer exists", systemImage: "folder.badge.questionmark")
        } else {
            Color.clear  // Not nothing: the task that loads the Project needs a view.
        }
    }

    @ViewBuilder
    private func sections(of project: Project) -> some View {
        ProjectGeneralSection(project: project, model: model)
        StatusSetSection(model: statuses)
        ProjectLabelSection(project: project, labels: labels)
        ProjectSubtaskSection(model: model)
        ProjectEstimateSection(project: project, model: model)
        #if os(macOS)
        ProjectSprintSection(project: project, model: model)  // The iPhone does not set up sprints.
        ProjectGitHubSection(project: project, model: model)  // Set up on the Mac only, which reads GitHub.
        #endif
        ProjectTrashSection(project: project, model: model, close: close)
    }

    #if os(macOS)
    @State private var width: CGFloat = 0
    private static let contentWidth: CGFloat = 640

    private var margin: CGFloat { max(0, (width - Self.contentWidth) / 2) }
    #endif
}

/// The name and the Project key.
private struct ProjectGeneralSection: View {
    let project: Project
    @Bindable var model: ProjectSettingsModel
    @FocusState private var isNaming: Bool
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Section {
            TextField("Name", text: $model.name)
                .focused($isNaming)
                .onSubmit(saveName)
                .onChange(of: isNaming) { if !isNaming, !scenePhase.isLeavingApp { saveName() } }
            LabeledContent {
                HStack {
                    TextField("Project key", text: $model.key.text)
                        .labelsHidden()
                        .monospaced()
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.characters)
                        #endif
                        .onSubmit(changeKey)
                    if model.canChangeKey {
                        Button("Change Key", action: changeKey)
                    }
                }
            } label: {
                Text("Project key")
                Text("A new key gives every Task a new Task key. The old ones still find them.")
            }
        }
    }

    private func saveName() { _Concurrency.Task { await model.saveName() } }
    private func changeKey() { _Concurrency.Task { await model.changeKey() } }
}

/// Moving the Project to Trash.
private struct ProjectTrashSection: View {
    let project: Project
    let model: ProjectSettingsModel
    let close: () -> Void
    @State private var isConfirming = false

    var body: some View {
        Section {
            LabeledContent {
                Button("Move to Trash…", role: .destructive) { isConfirming = true }
            } label: {
                Text("Delete Project")
                Text("Its Tasks and Notes go to Trash with it. Restoring the Project brings them all back.")
            }
        }
        .confirmationDialog("Move \(project.name) to Trash?", isPresented: $isConfirming) {
            Button("Move to Trash", role: .destructive) {
                _Concurrency.Task {
                    if await model.moveToTrash() { close() }
                }
            }
        } message: {
            Text("The Project, its Tasks and its Notes go to Trash. Restoring the Project brings them all back.")
        }
    }
}
