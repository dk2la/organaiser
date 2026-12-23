#if os(macOS)
import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Whether the issues of a connected repository become Tasks of the Project.
struct ProjectIssueSwitches: View {
    let row: GitHubSettingsModel.Row
    let model: GitHubSettingsModel

    var body: some View {
        Toggle(isOn: isOn) {
            Text("New issues become Tasks")
            Text("Title, description, state, labels, sub-issues and comments then follow GitHub. "
                + "Your own changes stay until the same thing changes there. Nothing is written to GitHub.")
        }
        .disabled(model.isReading)
        if row.repository.issuesSince != nil {
            Toggle(isOn: includesOlder) {
                Text("Older open issues too")
                Text("Those from before this was switched on.")
            }
            .disabled(model.isReading)
        }
    }

    private var isOn: Binding<Bool> {
        Binding { row.repository.issuesSince != nil } set: { isOn in
            _Concurrency.Task { await model.setIssueSync(of: row, to: isOn) }
        }
    }

    private var includesOlder: Binding<Bool> {
        Binding { row.repository.includesOlderIssues ?? false } set: { includesOlder in
            _Concurrency.Task { await model.setIncludesOlderIssues(of: row, to: includesOlder) }
        }
    }
}
#endif
