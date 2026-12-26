#if os(macOS)
import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Where the Tasks of a Project go when something happens to their pull requests and commits, for every target branch
/// and for branches of their own. Part of the GitHub settings; shown once a repository is connected.
struct ProjectStatusRulesSection: View {
    let settings: ProjectSettingsModel
    let gitHub: GitHubSettingsModel
    @State private var model: StatusRulesModel

    init(project: Project, settings: ProjectSettingsModel, gitHub: GitHubSettingsModel) {
        self.settings = settings
        self.gitHub = gitHub
        _model = State(initialValue: StatusRulesModel(commands: settings.commands, project: project.id))
    }

    var body: some View {
        // The task needs a view also while there is nothing to show.
        Section {
            if isShown {
                ForEach(model.branches.prefix(1)) { outcomes(of: $0) }
            }
        } header: {
            if isShown { Text("When a pull request changes") }
        } footer: {
            if isShown {
                Text("With several pull requests the Task moves when the last one gets there. Pull requests from "
                    + "outside the repository move no Task.")
            }
        }
        .task { await model.follow() }
        if isShown {
            ForEach(model.branches.dropFirst()) { rules in
                Section {
                    outcomes(of: rules)
                    Button("Remove Rules", role: .destructive) { run { await model.remove(rules) } }
                } header: {
                    Text("Into \(rules.branch ?? "")")
                }
            }
            branchField
            switches
        }
    }

    /// Projects without a repository stay simple, unless rules were set by a command.
    private var isShown: Bool {
        !gitHub.rows.isEmpty || model.branches.contains { $0.outcomes.contains(where: \.isOwn) }
    }

    private func outcomes(of rules: BranchStatusRules) -> some View {
        ForEach(rules.outcomes) { outcome in
            let selection = choice(for: outcome.event, on: rules)
            let asForEveryBranch = "As for every branch (\(name(of: model.branches.first?[outcome.event])))"
            ChoiceRow(
                outcome.event.name, valueName: name(of: selection.wrappedValue, orElse: asForEveryBranch),
                selection: selection
            ) {
                if rules.branch != nil {
                    Text(asForEveryBranch).tag(StatusRulesModel.Choice.asForEveryBranch)
                }
                Text("No action").tag(StatusRulesModel.Choice.noAction)
                Divider()
                ForEach(model.statuses) { Text($0.name).tag(StatusRulesModel.Choice.status($0.id)) }
            }
        }
    }

    private func name(of choice: StatusRulesModel.Choice, orElse asForEveryBranch: String) -> String {
        switch choice {
        case .asForEveryBranch: asForEveryBranch
        case .noAction: "No action"
        case .status(let id): model.statuses.first { $0.id == id }?.name ?? "No action"
        }
    }

    private func name(of outcome: BranchStatusRules.Outcome?) -> String { outcome?.status?.name ?? "No action" }

    private func choice(
        for event: StatusRuleEvent, on rules: BranchStatusRules
    ) -> Binding<StatusRulesModel.Choice> {
        Binding {
            model.choice(for: event, on: rules)
        } set: { new in
            run { await model.choose(new, for: event, on: rules) }
        }
    }

    private var branchField: some View {
        Section {
            HStack {
                TextField("Target branch", text: $model.newBranch, prompt: .prompt("Target branch: main or release/*"))
                    .autocorrectionDisabled()
                    .onSubmit { run { await model.addBranch() } }
                Button("Add") { run { await model.addBranch() } }
                    .disabled(model.newBranch.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let message = model.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(TextRole.callout.font)
                    .foregroundStyle(ColorRole.danger.color)
            }
        } footer: {
            Text("Other rules for pull requests into this branch. A * stands for any characters.")
        }
    }

    private var switches: some View {
        Section {
            ForEach(gitHub.rows) { row in
                Toggle(isOn: linksCommits(of: row)) {
                    Text("Link commits of \(row.repository.repository)")
                    Text("After a word such as “Fixes ORG-1”. A pushed commit counts as opened, one on the default "
                        + "branch as merged.")
                }
            }
            Toggle(isOn: settings.setting(\.startsWithBranchName, \.startsWithBranchName)) {
                Text("Start a Task when its branch name is copied")
                Text("It moves to the first Status in Started, unless it is there already.")
            }
        }
    }

    private func linksCommits(of row: GitHubSettingsModel.Row) -> Binding<Bool> {
        Binding {
            row.repository.commitsSince != nil
        } set: { new in
            run { await gitHub.linkCommits(of: row, new) }
        }
    }

    private func run(_ action: @escaping @MainActor () async -> Void) {
        _Concurrency.Task { await action() }
    }
}
#endif
