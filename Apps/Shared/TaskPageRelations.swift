import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Relations of the open Task by kind, each a way to the other Task. For the Mac and the iPhone.
struct TaskPageRelations: View {
    let model: TaskPageModel
    /// Opens the page of a Task.
    let open: (OrganaiserCore.Task.ID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            ForEach(model.relations) { group in
                VStack(alignment: .leading, spacing: 0) {
                    let isBlocker = group.kind == .blockedBy && model.isBlocked
                    Label(group.kind.title, systemImage: group.kind.systemImage)
                        .font(TrackerMetrics.current.valueFont.font)
                        .foregroundStyle((isBlocker ? ColorRole.trackerBlocked : .trackerTextSecondary).color)
                        .padding(.horizontal, Spacing.medium)
                        .padding(.bottom, Spacing.tiny)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(group.relations) { RelationRow(relation: $0, model: model, open: open) }
                }
            }
        }
    }
}

private struct RelationRow: View {
    let relation: TaskRelation
    let model: TaskPageModel
    let open: (OrganaiserCore.Task.ID) -> Void
    @State private var isHovered = false

    private var isClosed: Bool { relation.status.category.isClosed }

    #if os(macOS)
    private var showsRemove: Bool { isHovered }
    private static let removeInset = Spacing.medium
    #else
    private var showsRemove: Bool { true }
    private static let removeInset: CGFloat = 0
    #endif

    var body: some View {
        Button { open(relation.taskID) } label: {
            TrackerActionLabel(
                relation.title, icon: .status(StatusMark(relation.status, in: model.statuses)),
                color: isClosed ? .trackerTextSecondary : .text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, showsRemove ? Spacing.xxLarge : 0)
        }
        .buttonStyle(TrackerButtonStyle())
        .help("\(relation.key.description) \(relation.title)")
        .accessibilityLabel(
            "\(relation.kind.title) \(relation.key.description), \(relation.title), \(relation.status.name)")
        .accessibilityAction(named: "Remove Relation", remove)
        .overlay(alignment: .trailing) {
            if showsRemove {
                Button("Remove Relation", systemImage: "xmark", action: remove)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
                    .imageScale(.small)
                    .touchTarget()
                    .padding(.trailing, Self.removeInset)
                    .help("Remove from both Tasks")
            }
        }
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("Open", systemImage: "arrow.up.left.and.arrow.down.right") { open(relation.taskID) }
            Button("Remove Relation", systemImage: "xmark", role: .destructive, action: remove)
        }
    }

    private func remove() {
        _Concurrency.Task { await model.removeRelation(relation) }
    }
}

/// Says in the bar of the page that the Task cannot go on.
struct TaskPageBlockedMark: View {
    var body: some View {
        Label("Blocked", systemImage: "xmark.octagon.fill")  // As in rows and on cards.
            .labelStyle(.titleAndIcon)  // A title bar would drop the word.
            .font(TrackerMetrics.current.keyFont.font)
            .foregroundStyle(ColorRole.trackerBlocked.color)
            .fixedSize()  // And would cut the word short.
            .help("Another open Task blocks this one")
    }
}

extension TaskRelation.Kind {
    /// The heading over the Tasks of this kind, e.g. "Blocked by".
    var title: String { self == .related ? "Related" : name.prefix(1).uppercased() + name.dropFirst() }
}
