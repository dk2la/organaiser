import OrganaiserCore
import SwiftUI

/// All Projects, a form to create one, and a link to each Project's screen.
struct ProjectListView: View {
    @State private var model: ProjectListModel

    init(commands: CommandLayer) {
        _model = State(initialValue: ProjectListModel(commands: commands))
    }

    var body: some View {
        List {
            Section("New Project") {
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
                        .font(.callout)
                        .foregroundStyle(.red)
                }
            }
            Section("Projects") {
                if model.projects.isEmpty {
                    Text("No Projects yet.").foregroundStyle(.secondary)
                }
                ForEach(model.projects) { project in
                    NavigationLink {
                        ProjectView(commands: model.commands, projectKey: project.key)
                    } label: {
                        HStack {
                            Text(project.name)
                            Spacer()
                            Text(project.key)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Projects")
        .task {
            await model.refresh()
            await model.followUpdates()
        }
    }
}
