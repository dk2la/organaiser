#if os(iOS)
import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The iPhone board (prototype `phoneTracker`): one column at a time, a Status or a category. Chips with the
/// Task counts sit over a single column of Task cards; swipe or tap a chip to change the column.
struct PhoneBoard: View {
    let board: ViewResult
    let actions: BoardActions
    let newTaskField: NewTaskField

    @State private var selectedColumnID: TaskGroup.ID?

    /// The shown column: the chosen one while it exists, else the first.
    private var shownColumnID: TaskGroup.ID? {
        if let selectedColumnID, board.groups.contains(where: { $0.id == selectedColumnID }) {
            return selectedColumnID
        }
        return board.groups.first?.id
    }

    private var selection: Binding<TaskGroup.ID?> {
        Binding(get: { shownColumnID }, set: { selectedColumnID = $0 })
    }

    var body: some View {
        VStack(spacing: 0) {
            chips
            TabView(selection: selection) {
                ForEach(Array(board.groups.enumerated()), id: \.element.id) { index, column in
                    PhoneColumn(
                        column: column,
                        board: board,
                        index: index,
                        actions: actions,
                        newTaskField: column.id == board.newTaskGroupID ? newTaskField : nil,
                        show: { selectedColumnID = $0 }
                    )
                    .tag(Optional(column.id))
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .background(ColorRole.surface.color)
        }
        .animation(.default, value: shownColumnID)
    }

    private var chips: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.medium) {
                    ForEach(board.groups) { column in
                        Button {
                            selectedColumnID = column.id
                        } label: {
                            StatusChip(
                                column.name,
                                count: column.tasks.count,
                                isSelected: column.id == shownColumnID
                            )
                        }
                        .buttonStyle(.plain)
                        .id(column.id)
                    }
                }
                .padding(.horizontal, Spacing.xLarge)
                .padding(.top, Spacing.xSmall)
                .padding(.bottom, Spacing.mediumPlus)
            }
            .onChange(of: shownColumnID) { _, id in
                withAnimation { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }
}

/// One column's Tasks on the iPhone: pager dots, the "+ New Task" field in the first Backlog column, the cards,
/// the note about older closed Tasks and links to the neighboring columns.
private struct PhoneColumn: View {
    let column: TaskGroup
    let board: ViewResult
    let index: Int
    let actions: BoardActions
    let newTaskField: NewTaskField?
    let show: (TaskGroup.ID) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.medium) {
                pager
                if let newTaskField { newTaskField }
                ForEach(column.tasks) { task in
                    Button {
                        actions.open(task)
                    } label: {
                        TaskCard(actions.cardContent(for: task, in: column, of: board))
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        MoveMenu(task: task, statuses: board.statuses(for: task)) { actions.move(task.id, $0) }
                        Divider()
                        Button("Delete", role: .destructive) { actions.delete(task) }
                    }
                }
                if column.tasks.isEmpty {
                    note(board.status(of: column) == nil ? "No Tasks in this category." : "No Tasks in this Status.")
                }
                if board.category(of: column)?.isClosed ?? false {
                    note(olderTasksNote(column, of: board)
                        ?? "\(column.name) shows the last \(ClosedTasks.daysInWeek) days.")
                }
                neighbors
            }
            .padding(.horizontal, Spacing.xLarge)
            .padding(.top, Spacing.large)
            // Room for the floating Capture button above the tab bar.
            .padding(.bottom, CaptureButtonStyle.floatingContentClearance)
        }
    }

    private var pager: some View {
        HStack(spacing: Spacing.small) {
            ForEach(board.groups.indices, id: \.self) { dot in
                Circle()
                    .fill(dot == index ? ColorRole.text.color : ColorRole.textQuaternary.color)
                    .frame(width: BoardColumnStyle.pagerDotDiameter, height: BoardColumnStyle.pagerDotDiameter)
            }
        }
        .padding(.vertical, Spacing.xSmall)
        .accessibilityHidden(true)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(TextRole.footnote.font)
            .foregroundStyle(ColorRole.textSecondary.color)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    private var neighbors: some View {
        HStack {
            if index > 0 {
                let previous = board.groups[index - 1]
                Button("‹ \(previous.name)") { show(previous.id) }
            }
            Spacer()
            if index < board.groups.count - 1 {
                let next = board.groups[index + 1]
                Button("\(next.name) ›") { show(next.id) }
            }
        }
        .padding(.top, Spacing.xSmall)
    }
}
#endif
