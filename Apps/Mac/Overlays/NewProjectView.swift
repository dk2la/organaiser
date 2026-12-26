import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The dialog for a new Project (`project()` of the redesign prototype): its name and its key, which is suggested from
/// the name. What it creates is decided in `NewProjectModel`.
struct NewProjectView: View {
    @Bindable var project: NewProjectModel
    @FocusState private var focus: Field?

    private enum Field { case name, key }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                TextField("Project name", text: $project.name, prompt: .panelPrompt("Project name"))
                    .font(PanelFont.name)
                    .foregroundStyle(ColorRole.text.color)
                    .focused($focus, equals: .name)
                    .frame(height: 32)
                TextField("Project key", text: $project.key, prompt: .panelPrompt("Key"))
                    .font(TextRole.body.font)
                    .foregroundStyle(ColorRole.textSecondary.color)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .key)
                    .frame(width: 120, height: 23)
            }
            .textFieldStyle(.plain)
            .onSubmit(create)
            .padding(.horizontal, 2)  // Browsers keep this much inside a field.
            .padding(18)
            PanelFooter {
                Text(project.note)
                Spacer(minLength: 0)
                Button("Create Project ↩", action: create)
                    .buttonStyle(AppButtonStyle())
            }
        }
        .defaultFocus($focus, .name)
        .task { focus = .name }  // As the panel appears its window may not take the focus yet.
        .accessibilityLabel(AppAction.newProject.title)
    }

    private func create() {
        if project.name.isEmpty {
            focus = .name
        } else if project.key.isEmpty || project.hasProblem {
            focus = .key
        }
        project.create()
    }
}
