import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Activity log: every change, newest first, with its time, Actor and Undo. What it does is decided in
/// `ActivityLogModel`.
struct ActivityLogView: View {
    @State private var model: ActivityLogModel

    init(commands: CommandLayer) {
        _model = State(initialValue: ActivityLogModel(commands: commands))
    }

    var body: some View {
        VStack(spacing: 0) {
            if let message = model.errorMessage { ErrorBanner(message: message) }
            entries
        }
        .overlay {
            if model.entries.isEmpty { EmptyMessage("No changes yet. What you and Agents change appears here.") }
        }
        .screenBar(Area.activityLog.title) { ActorFilterMenu(filter: $model.actorFilter) }
        .offersActions(of: model)
        .task {
            await model.refresh()
            await model.followUpdates()
        }
    }

    @ViewBuilder private var entries: some View {
        #if os(macOS)
        RowList(items: model.entries, highlighted: model.highlighted?.id) { entry in
            ActivityRow(entry: entry, isHighlighted: entry.id == model.highlighted?.id) {
                model.highlight(entry)
            } undo: {
                undo(entry)
            }
        }
        #else
        List(model.entries) { entry in
            ActivityEntryRow(entry: entry) { undo(entry) }
                .swipeActions(edge: .trailing) { Button("Undo") { undo(entry) } }
                .contextMenu { Button("Undo", systemImage: "arrow.uturn.backward") { undo(entry) } }
        }
        .listStyle(.plain)
        #endif
    }

    private func undo(_ entry: ActivityEntry) {
        _Concurrency.Task { await model.undo(entry) }
    }
}

/// Whose changes the list shows, as a chip that opens a menu.
private struct ActorFilterMenu: View {
    @Binding var filter: ActorFilter?

    private static let choices: [(title: String, filter: ActorFilter?)] = [
        ("Everyone", nil), ("You", .user), ("Agents", .agent), ("Automatic", .automatic)
    ]

    var body: some View {
        Menu {
            Picker("Actor", selection: $filter) {
                ForEach(Self.choices, id: \.title) { Text($0.title).tag($0.filter) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            AppIcon("person")
            Text(Self.choices.first { $0.filter == filter }?.title ?? "")
        }
        #if os(macOS)
        .menuStyle(.button)
        .buttonStyle(ChipButtonStyle())
        .menuIndicator(.hidden)
        .fixedSize()
        #endif
        .accessibilityLabel("Actor")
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

/// The time of a change or a deletion in one line.
private struct RowTime: View {
    let time: Date

    var body: some View {
        Text(time, format: .dateTime.day().month().hour().minute())
            .font(TextRole.callout.font)
            .monospacedDigit()
            .foregroundStyle(ColorRole.textSecondary.color)
    }
}

#if os(macOS)
/// One change: when, who and what. The whole text shows when the pointer rests on it.
private struct ActivityRow: View {
    let entry: ActivityEntry
    let isHighlighted: Bool
    let highlight: () -> Void
    let undo: () -> Void

    var body: some View {
        let actor = ActorMarker.pill(for: entry.actor)
        ListRow(isHighlighted: isHighlighted, highlight: highlight) {
            RowTime(time: entry.time).frame(width: 104, alignment: .leading)
            HStack(spacing: Spacing.small) {
                AppIcon(actor.systemImage?.replacing(".fill", with: "") ?? "person")
                Text(actor.text).font(TextRole.callout.font)
            }
            .foregroundStyle(ColorRole.textSecondary.color)
            .frame(width: 144, alignment: .leading)
            Text(entry.summary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(entry.summary)
        } buttons: {
            Button("Undo", action: undo)
                .buttonStyle(AppButtonStyle(isQuiet: true))
                .help(AppAction.undoEntry.tooltip)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.time.formatted(.dateTime.day().month().hour().minute())), \(actor.text): "
            + entry.summary)
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
        .accessibilityAction(named: "Undo", undo)
        .contextMenu { Button("Undo", action: undo) }
    }
}
#else
/// One Activity log entry on the iPhone: what changed, then who changed it and when.
private struct ActivityEntryRow: View {
    let entry: ActivityEntry
    let undo: () -> Void

    var body: some View {
        let actor = ActorMarker.pill(for: entry.actor)
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            Text(entry.summary)
            HStack(spacing: Spacing.small) {
                Text(actor.text)
                    .font(TextRole.callout.font)
                    .foregroundStyle(ColorRole.textSecondary.color)
                RowTime(time: entry.time)
            }
        }
        .padding(.vertical, Spacing.tiny)
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Undo", undo)
    }
}
#endif
