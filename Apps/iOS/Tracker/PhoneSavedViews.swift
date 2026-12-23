import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Saved views in the iPhone's list of views. The pinned ones can be dragged into another order.
struct PhoneSavedViewRows: View {
    let actions: TaskActionsModel
    let isPinned: Bool
    let open: (TrackerViewID) -> Void

    var body: some View {
        ForEach(actions.tracker.savedViews.filter { $0.isPinned == isPinned }) { view in
            Button { open(.saved(view.id)) } label: {
                TrackerSidebarRow(.savedView(view)).padding(.horizontal, Spacing.medium)
            }
            .buttonStyle(TrackerRowButtonStyle())
            .contextMenu {
                PhoneSavedViewActions(
                    groups: actions.savedViewActions(for: view.id),
                    title: { actions.title(of: $0, savedView: view.id) },
                    perform: { actions.perform($0, onSavedView: view.id) })
            }
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
        }
        .onMove(perform: isPinned ? { actions.movePinnedViews(from: $0, to: $1) } : nil)
    }
}

/// What can be done with a Saved view or the open view: the list of the Mac's menus.
struct PhoneSavedViewActions: View {
    let groups: [[AppAction]]
    let title: (AppAction) -> String
    let perform: (AppAction) -> Void

    init(groups: [[AppAction]], title: @escaping (AppAction) -> String, perform: @escaping (AppAction) -> Void) {
        self.groups = groups
        self.title = title
        self.perform = perform
    }

    /// For the open view.
    init(actions: TaskActionsModel) {
        self.init(
            groups: actions.openViewActions, title: { actions.title(of: $0) }, perform: { actions.perform($0) })
    }

    var body: some View {
        ForEach(groups, id: \.self) { group in
            Section {
                ForEach(group, id: \.self) { action in
                    Button(role: action == .deleteView ? .destructive : nil) { perform(action) } label: {
                        if case .symbol(let name) = TaskPropertyIcon(action) {
                            Label(title(action), systemImage: name)
                        } else {
                            Text(title(action))
                        }
                    }
                }
            }
        }
    }
}

/// Errors, and what an action did or why it did nothing; the latter goes away by itself.
struct PhoneTrackerMessages: View {
    let actions: TaskActionsModel

    private var tracker: TrackerModel { actions.tracker }

    var body: some View {
        if let message = tracker.errorMessage {
            banner(message, color: .danger) { tracker.errorMessage = nil }
        } else if let notice = actions.notice {
            banner(notice, color: .text) { actions.notice = nil }
                .task(id: notice) {
                    try? await _Concurrency.Task.sleep(for: .seconds(5))
                    if !_Concurrency.Task.isCancelled { actions.notice = nil }
                }
        }
    }

    private func banner(_ text: String, color: ColorRole, close: @escaping () -> Void) -> some View {
        HStack(spacing: Spacing.medium) {
            Text(text)
                .font(TextRole.callout.font)
                .foregroundStyle(color.color)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Close", systemImage: "xmark", action: close)
                .labelStyle(.iconOnly)
                .frame(
                    minWidth: TrackerMetrics.current.minimumTarget, minHeight: TrackerMetrics.current.minimumTarget)
        }
        .padding(.leading, Spacing.xLarge)
        .padding(.trailing, Spacing.xSmall)
        .background(ColorRole.trackerGroupHeader.color)
    }
}
