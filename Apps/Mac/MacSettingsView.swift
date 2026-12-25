import OrganaiserCore
import OrganaiserDesign
import OrganaiserMCP
import SwiftUI

/// What the settings pages change.
struct MacSettings {
    let hotkeys: HotkeysModel
    let voice: CaptureSettingsModel
    let agentAccess: AgentAccessModel
    let notifications: NotificationSettingsModel
}

extension EnvironmentValues {
    /// `OrganaiserMacApp` sets it.
    @Entry var macSettings: MacSettings?
}

/// The settings of the app in the main window: the pages on the left, as the list of Notes is, and the open one.
struct MacSettingsView: View {
    let page: SettingsPage
    let navigator: AppNavigator
    @Environment(\.macSettings) private var settings

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 1) {
                ForEach(SettingsPage.allCases) { PageRow(page: $0, isShown: $0 == page, navigator: navigator) }
                Spacer()
            }
            .padding(Spacing.medium)
            .frame(width: 216)
            .edgeLine(.trailing)
            if let settings { content(settings).id(page) }
        }
        .screenBar("Settings")
    }

    @ViewBuilder
    private func content(_ settings: MacSettings) -> some View {
        switch page {
        case .hotkeys: HotkeySettingsView(hotkeys: settings.hotkeys)
        case .voice: CaptureSettingsView(settings: settings.voice)
        case .agentAccess: AgentAccessSettingsView(access: settings.agentAccess)
        case .notifications: NotificationSettingsView(settings: settings.notifications)
        }
    }
}

private struct PageRow: View {
    let page: SettingsPage
    let isShown: Bool
    let navigator: AppNavigator
    @State private var isHovered = false

    var body: some View {
        Button { navigator.open(settings: page) } label: {
            TrackerSidebarRow(
                TrackerSidebarContent(title: page.title, systemImage: page.systemImage),
                state: isShown ? .selected : isHovered ? .hovered : [])
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }
}
