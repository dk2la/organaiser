import OrganaiserCore
import SwiftUI

/// The settings of a Project on the iPhone, in a sheet or pushed. What is set up on the Mac only shows here without
/// controls or not at all; each section decides that.
struct PhoneProjectSettings: View {
    let commands: CommandLayer
    let projectID: Project.ID
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ProjectSettingsView(commands: commands, projectID: projectID) { dismiss() }
            .navigationBarTitleDisplayMode(.inline)
    }
}
