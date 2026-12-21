import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Notification settings: whether this device shows the morning Planned-date notification and when it
/// fires. Used by the Mac Settings window and the iPhone Settings tab.
struct NotificationSettingsView: View {
    let settings: NotificationSettingsModel

    var body: some View {
        Form {
            Section {
                Toggle(
                    "Morning notification on this device",
                    isOn: Binding(get: { settings.isEnabled }, set: { settings.setEnabled($0) }))
                FieldRow("Time") {
                    DatePicker(
                        "Time",
                        selection: Binding(get: { settings.time }, set: { settings.setTime($0) }),
                        displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .disabled(!settings.isEnabled)
                }
            } header: {
                SectionHeader("Planned dates")
            } footer: {
                Text("""
                    One notification on each day with planned Tasks, listing them. \
                    No notification on days with nothing planned. \
                    Each device has its own setting, so you can get it on only one of them.
                    """)
            }
        }
        .formStyle(.grouped)
        .task { await settings.load() }
    }
}
