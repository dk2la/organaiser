import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Activity log: every change, newest first, with its time, Actor and an Undo button.
/// Mac: a table (When | Actor | Change | Undo) as in the prototype; iPhone: a list of rows.
struct ActivityLogView: View {
    @State private var model: ActivityLogModel

    init(commands: CommandLayer) {
        _model = State(initialValue: ActivityLogModel(commands: commands))
    }

    var body: some View {
        VStack(spacing: 0) {
            if let message = model.errorMessage {
                ErrorBanner(message: message)
            }
            entries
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
                    Text("Automatic").tag(ActorFilter?.some(.automatic))
                }
                .pickerStyle(.segmented)
            }
        }
        .task {
            await model.refresh()
            await model.followUpdates()
        }
    }

    @ViewBuilder private var entries: some View {
        #if os(macOS)
        Table(model.entries) {
            TableColumn("When") { entry in
                Text(entry.time, format: .dateTime.day().month().hour().minute())
                    .monospacedDigit()
                    .foregroundStyle(ColorRole.textSecondary.color)
            }
            .width(min: 90, ideal: 110, max: 140)
            TableColumn("Actor") { entry in
                Pill(ActorMarker.pill(for: entry.actor))
            }
            .width(min: 70, ideal: 130, max: 220)
            TableColumn("Change") { entry in
                Text(entry.summary).lineLimit(2)
            }
            TableColumn("") { entry in
                Button("Undo") { undo(entry) }
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(64)
        }
        #else
        List(model.entries) { entry in
            ActivityEntryRow(entry: entry) { undo(entry) }
                .swipeActions(edge: .trailing) {
                    Button("Undo") { undo(entry) }
                }
        }
        #endif
    }

    private func undo(_ entry: ActivityEntry) {
        _Concurrency.Task { await model.undo(entry) }
    }
}

/// An error above a list, in the danger color.
struct ErrorBanner: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle")
            .foregroundStyle(ColorRole.danger.color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.xLarge)
            .padding(.vertical, Spacing.medium)
    }
}

#if os(iOS)
/// One Activity log entry on the iPhone: what changed, then who changed it and when.
private struct ActivityEntryRow: View {
    let entry: ActivityEntry
    let undo: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                Text(entry.summary)
                HStack(spacing: Spacing.small) {
                    Pill(ActorMarker.pill(for: entry.actor))
                    Text(entry.time, format: .dateTime.day().month().hour().minute())
                        .font(TextRole.caption.font)
                        .monospacedDigit()
                        .foregroundStyle(ColorRole.textSecondary.color)
                }
            }
            Spacer()
            Button("Undo", action: undo)
                .buttonStyle(.borderless)
        }
        .padding(.vertical, Spacing.tiny)
    }
}
#endif
