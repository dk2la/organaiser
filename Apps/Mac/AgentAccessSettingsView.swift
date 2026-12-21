import AppKit
import OrganaiserDesign
import OrganaiserMCP
import SwiftUI

/// Agent access settings (Mac only): turns the local MCP server on and off and shows how to connect.
struct AgentAccessSettingsView: View {
    let access: AgentAccessModel

    var body: some View {
        Form {
            Section {
                Toggle("Allow Agents to use Organaiser", isOn: Binding(
                    get: { access.isEnabled },
                    set: { enabled in _Concurrency.Task { await access.setEnabled(enabled) } }
                ))
                statusRow
            } header: {
                SectionHeader("MCP server")
            } footer: {
                Text("""
                    Agents such as Claude can then do everything you can do by hand. Their changes apply \
                    directly and appear in the Activity log, where you can undo them. The server is \
                    reachable only from this Mac and only while Organaiser is running.
                    """)
            }

            Section {
                FieldRow("Endpoint") {
                    Text(access.endpointText).textSelection(.enabled).font(TextRole.code.font)
                }
                HStack {
                    Text(access.claudeCodeCommand)
                        .textSelection(.enabled)
                        .font(TextRole.code.font)
                        .lineLimit(2)
                    Spacer()
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(access.claudeCodeCommand, forType: .string)
                    }
                }
            } header: {
                SectionHeader("Connect Claude Code")
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var statusRow: some View {
        switch access.status {
        case .off:
            Label("Off", systemImage: "circle").foregroundStyle(ColorRole.textSecondary.color)
        case .listening:
            Label("On: listening on \(access.endpointText)", systemImage: "circle.fill")
                .foregroundStyle(ColorRole.pillSuccessText.color)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(ColorRole.pillDueSoonText.color)
        }
    }
}
