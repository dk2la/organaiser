import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Activity log: every change, newest first, with its time, Actor and an Undo button.
struct ActivityLogView: View {
    @State private var model: ActivityLogModel

    init(commands: CommandLayer) {
        _model = State(initialValue: ActivityLogModel(commands: commands))
    }

    var body: some View {
        List {
            if let message = model.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
            }
            ForEach(model.entries) { entry in
                ActivityEntryRow(entry: entry) {
                    _Concurrency.Task { await model.undo(entry) }
                }
            }
        }
        .overlay {
            if model.entries.isEmpty {
                ContentUnavailableView(
                    "No changes",
                    systemImage: Area.activityLog.systemImage,
                    description: Text("Changes by you and by Agents appear here.")
                )
            }
        }
        .navigationTitle(Area.activityLog.title)
        .toolbar {
            ToolbarItem {
                Picker("Actor", selection: $model.actorFilter) {
                    Text("Everyone").tag(ActorFilter?.none)
                    Text("You").tag(ActorFilter?.some(.user))
                    Text("Agents").tag(ActorFilter?.some(.agent))
                }
                .pickerStyle(.segmented)
            }
        }
        .task {
            await model.refresh()
            await model.followUpdates()
        }
    }
}

/// One Activity log entry: what changed, who changed it and when.
private struct ActivityEntryRow: View {
    let entry: ActivityEntry
    let undo: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.summary)
                let marker = ActorMarker.marker(for: entry.actor)
                HStack(spacing: 6) {
                    Label(marker.label, systemImage: marker.systemImage)
                    Text(entry.time, format: .dateTime.day().month().hour().minute())
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Undo", action: undo)
                .buttonStyle(.borderless)
        }
        .padding(.vertical, 2)
    }
}
