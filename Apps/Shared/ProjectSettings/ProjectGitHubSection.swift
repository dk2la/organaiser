import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The repositories of a Project on GitHub and how reading them goes, and the token. The iPhone shows the repositories
/// only, because the Mac reads them.
struct ProjectGitHubSection: View {
    private let project: Project
    private let settings: ProjectSettingsModel
    @State private var model: GitHubSettingsModel

    init(project: Project, model: ProjectSettingsModel) {
        self.project = project
        settings = model
        _model = State(initialValue: GitHubSettingsModel(commands: model.commands, project: project.id))
    }

    var body: some View {
        repositories
            .task { await model.follow() }
        ProjectStatusRulesSection(project: project, settings: settings, gitHub: model)
        if model.readsGitHub { GitHubTokenSection(model: model) }
    }

    private var repositories: some View {
        Section {
            ForEach(model.rows) { row in
                GitHubRepositoryRow(row: row, model: model)
                ProjectIssueSwitches(row: row, model: model)
            }
            HStack {
                TextField("Repository", text: $model.newRepository, prompt: Text("owner/name"))
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .onSubmit(connect)
                Button("Connect", action: connect)
                    .disabled(model.newRepository.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let message = model.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(TextRole.callout.font)
                    .foregroundStyle(ColorRole.danger.color)
            }
        } header: {
            Text("GitHub")
        } footer: {
            Text(model.readsGitHub
                ? "Pull requests that name a Task key, in the branch, the title or after a word such as “Fixes”, "
                    + "are linked to the Task."
                : "The Mac app reads these repositories. What it finds arrives here through iCloud.")
        }
    }

    private func connect() {
        _Concurrency.Task { await model.connect() }
    }
}

/// A connected repository: when it was read, or why it could not be.
private struct GitHubRepositoryRow: View {
    let row: GitHubSettingsModel.Row
    let model: GitHubSettingsModel

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: Spacing.tiny) {
                Text(row.repository.repository)
                    .font(TextRole.body.font)
                if let status = row.status { state(status) }
            }
            Spacer(minLength: Spacing.medium)
            if row.status != nil {
                Button("Refresh", systemImage: "arrow.clockwise") { _Concurrency.Task { await model.read() } }
                    .labelStyle(.iconOnly)
                    .disabled(model.isReading)
                    .help("Read all connected repositories now")
            }
            Button("Disconnect", role: .destructive) { _Concurrency.Task { await model.disconnect(row) } }
                .help("The links made so far stay")
        }
        .buttonStyle(.borderless)
    }

    @ViewBuilder private func state(_ status: GitHubRepositoryStatus) -> some View {
        if let problem = status.problem {
            Label(problem, systemImage: "exclamationmark.triangle")
                .font(TextRole.callout.font)
                .foregroundStyle(ColorRole.danger.color)
            if let next = status.nextTry, !status.needsToken {
                secondary("Next try at \(next.formatted(date: .omitted, time: .shortened))")
            }
        } else if model.isReading {
            secondary("Reading…")
        } else if let readAt = status.readAt {
            secondary("Read \(readAt.formatted(date: .abbreviated, time: .shortened))")
        } else {
            secondary("Not read yet")
        }
    }

    private func secondary(_ text: String) -> some View {
        Text(text)
            .font(TextRole.callout.font)
            .foregroundStyle(ColorRole.textSecondary.color)
    }
}

/// The token: a secure field until one is saved, then only its masked form.
private struct GitHubTokenSection: View {
    let model: GitHubSettingsModel
    @State private var entered = ""
    @State private var isReplacing = false

    var body: some View {
        Section {
            if let masked = model.maskedToken, !isReplacing {
                LabeledContent("Token") {
                    Text(masked).font(TextRole.code.font)
                }
                HStack {
                    Button("Replace") { isReplacing = true }
                    Button("Remove", role: .destructive) { _Concurrency.Task { await model.removeToken() } }
                }
                .buttonStyle(.borderless)
            } else {
                SecureField("Token", text: $entered, prompt: Text("github_pat_…"))
                    .onSubmit(save)
                HStack {
                    Button("Save", action: save)
                        .disabled(entered.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if isReplacing { Button("Cancel", action: close) }
                }
                .buttonStyle(.borderless)
            }
        } header: {
            Text("GitHub token")
        } footer: {
            VStack(alignment: .leading, spacing: Spacing.small) {
                Text(
                    "One token for all Projects, stored in your Keychain and sent only to GitHub. Agents never see it. "
                        + "Create a fine-grained token with read access to Pull requests, Issues and Contents "
                        + "of the repositories you connect.")
                if let page = URL(string: "https://github.com/settings/personal-access-tokens/new") {
                    Link("Create a token on GitHub", destination: page)
                }
            }
        }
    }

    private func save() {
        let token = entered
        close()
        _Concurrency.Task { await model.saveToken(token) }
    }

    private func close() {
        entered = ""
        isReplacing = false
    }
}
