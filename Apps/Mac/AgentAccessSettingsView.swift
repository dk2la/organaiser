import AppKit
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
                Text("MCP server")
            } footer: {
                Text("""
                    Agents such as Claude can then do everything you can do by hand. Their changes apply \
                    directly and appear in the Activity log, where you can undo them. The server is \
                    reachable only from this Mac and only while Organaiser is running.
                    """)
            }

            Section("Connect Claude Code") {
                LabeledContent("Endpoint") {
                    Text(access.endpointText).textSelection(.enabled).monospaced()
                }
                HStack {
                    Text(access.claudeCodeCommand)
                        .textSelection(.enabled)
                        .monospaced()
                        .lineLimit(2)
                    Spacer()
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(access.claudeCodeCommand, forType: .string)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var statusRow: some View {
        switch access.status {
        case .off:
            Label("Off", systemImage: "circle").foregroundStyle(.secondary)
        case .listening:
            Label("On: listening on \(access.endpointText)", systemImage: "circle.fill").foregroundStyle(.green)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
        }
    }
}
