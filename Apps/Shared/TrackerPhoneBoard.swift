#if os(iOS)
import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The iPhone board (prototype `phoneTracker`): one Status at a time. Status chips with their Task counts
/// sit over a single column of Task cards; swipe or tap a chip to change the Status.
struct PhoneBoard: View {
    let board: Board
    let actions: BoardActions
    let newTaskField: NewTaskField

    @State private var selectedStatusID: Status.ID?

    private var statuses: [Status] { board.columns.map(\.status) }

    /// The shown Status: the chosen one while it exists, else the first.
    private var shownStatusID: Status.ID? {
        if let selectedStatusID, statuses.contains(where: { $0.id == selectedStatusID }) { return selectedStatusID }
        return statuses.first?.id
    }

    private var selection: Binding<Status.ID?> {
        Binding(get: { shownStatusID }, set: { selectedStatusID = $0 })
    }

    var body: some View {
        VStack(spacing: 0) {
            chips
            TabView(selection: selection) {
                ForEach(Array(board.columns.enumerated()), id: \.element.id) { index, column in
                    PhoneColumn(
                        column: column,
                        board: board,
                        index: index,
                        actions: actions,
                        newTaskField: column.id == board.newTaskStatusID ? newTaskField : nil,
                        show: { selectedStatusID = $0 }
                    )
                    .tag(Optional(column.status.id))
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .background(ColorRole.surface.color)
        }
        .animation(.default, value: shownStatusID)
    }

    private var chips: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.medium) {
                    ForEach(board.columns) { column in
                        Button {
                            selectedStatusID = column.status.id
                        } label: {
                            StatusChip(
                                column.status.name,
                                count: column.tasks.count,
                                isSelected: column.status.id == shownStatusID
                            )
                        }
                        .buttonStyle(.plain)
                        .id(column.status.id)
                    }
                }
                .padding(.horizontal, Spacing.xLarge)
                .padding(.top, Spacing.xSmall)
                .padding(.bottom, Spacing.mediumPlus)
            }
            .onChange(of: shownStatusID) { _, id in
                withAnimation { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }
}

/// One Status's Tasks on the iPhone: pager dots, the "+ New Task" field in the first Backlog Status, the cards, the
/// note about older closed Tasks and links to the neighboring Statuses.
private struct PhoneColumn: View {
    let column: BoardColumn
    let board: Board
    let index: Int
    let actions: BoardActions
    let newTaskField: NewTaskField?
    let show: (Status.ID) -> Void

    private var statuses: [Status] { board.columns.map(\.status) }

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.medium) {
                pager
                if let newTaskField { newTaskField }
                ForEach(column.tasks) { task in
                    Button {
                        actions.open(task)
                    } label: {
                        TaskCard(actions.cardContent(for: task, in: column, today: board.today))
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        MoveMenu(task: task, statuses: statuses) { actions.move(task.id, $0) }
                        Divider()
                        Button("Delete", role: .destructive) { actions.delete(task) }
                    }
                }
                if column.tasks.isEmpty {
                    note("No Tasks in this Status.")
                }
                if column.status.category.isClosed {
                    note(olderTasksNote(column)
                        ?? "\(column.status.name) shows the last \(Board.recentlyClosedDays) days.")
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
            ForEach(statuses.indices, id: \.self) { dot in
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
                let previous = statuses[index - 1]
                Button("‹ \(previous.name)") { show(previous.id) }
            }
            Spacer()
            if index < statuses.count - 1 {
                let next = statuses[index + 1]
                Button("\(next.name) ›") { show(next.id) }
            }
        }
        .padding(.top, Spacing.xSmall)
    }
}
#endif
