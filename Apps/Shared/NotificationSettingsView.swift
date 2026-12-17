import OrganaiserCore
import SwiftUI

/// Notification settings: when the morning Planned-date notification fires. Used by the Mac Settings
/// window and the iPhone Settings tab.
struct NotificationSettingsView: View {
    let settings: NotificationSettingsModel

    var body: some View {
        Form {
            Section {
                DatePicker(
                    "Morning notification",
                    selection: Binding(get: { settings.time }, set: { settings.setTime($0) }),
                    displayedComponents: .hourAndMinute)
            } header: {
                Text("Planned dates")
            } footer: {
                Text("""
                    One notification on each day with planned Tasks, listing them. \
                    No notification on days with nothing planned.
                    """)
            }
        }
        .formStyle(.grouped)
        .task { await settings.load() }
    }
}
