import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// All Projects, a form to create one, and a link to the settings of each.
struct ProjectListView: View {
    @State private var model: ProjectListModel
    @Environment(AppNavigator.self) private var navigator: AppNavigator?

    init(commands: CommandLayer) {
        _model = State(initialValue: ProjectListModel(commands: commands))
    }

    var body: some View {
        List {
            Section {
                TextField("Name", text: $model.newName)
                    .onChange(of: model.newName) { model.errorMessage = nil }
                TextField("Project key, e.g. ORG", text: $model.newKey)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.characters)
                    #endif
                    .onChange(of: model.newKey) { model.errorMessage = nil }
                    .onSubmit { _Concurrency.Task { await model.createProject() } }
                Button("Create Project") { _Concurrency.Task { await model.createProject() } }
                if let message = model.errorMessage {
                    Text(message)
                        .font(TextRole.callout.font)
                        .foregroundStyle(ColorRole.danger.color)
                }
            } header: {
                SectionHeader("New Project")
            } footer: {
                Text("Task keys are built from the Project key: KEY-1, KEY-2, …")
            }
            Section {
                if model.projects.isEmpty {
                    Text("No Projects yet.").foregroundStyle(ColorRole.textSecondary.color)
                }
                ForEach(model.projects) { project in
                    #if os(macOS)
                    Button { navigator?.open(.projectSettings(project.id)) } label: { row(for: project) }
                        .buttonStyle(.plain)
                    #else
                    NavigationLink {
                        PhoneProjectSettings(commands: model.commands, projectID: project.id)
                    } label: {
                        row(for: project)
                    }
                    #endif
                }
            } header: {
                SectionHeader("Projects", trailing: model.projects.isEmpty ? nil : "\(model.projects.count)")
            }
        }
        .screenBar("Projects")
        .task {
            await model.refresh()
            await model.followUpdates()
        }
    }

    private func row(for project: Project) -> some View {
        HStack {
            Text(project.name)
            Spacer()
            TaskKeyLabel(project.key)
        }
    }
}
