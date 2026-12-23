import OrganaiserCore
import OrganaiserDesign
import SwiftUI
import UniformTypeIdentifiers

// Dragging Tasks in the list and on the board. Everything is decided by `TaskActionsModel`: here is only what macOS
// needs to tell it where the pointer is, and the drawing of `dropMark`.

private extension UTType {
    /// Dragged Tasks. Only this app takes them, and the model knows which they are.
    static let taskDrag = UTType(exportedAs: "com.dk2la.organaiser.task-drag")
}

extension View {
    /// Lets the user drag the Task of `row`, or the selection it is part of.
    func dragsTasks(from row: TaskActionsModel.Row, content: TaskItemContent, actions: TaskActionsModel) -> some View {
        onDrag {
            let provider = NSItemProvider()
            // Without a type there is nothing to drag, as in the search results.
            guard !actions.startDrag(row).isEmpty else { return provider }
            provider.registerDataRepresentation(for: .taskDrag, visibility: .all) { completion in
                completion(Data("Tasks".utf8), nil)
                return nil
            }
            return provider
        } preview: {
            DragPicture(row: row, content: content, actions: actions)
        }
    }

    /// Lets dragged Tasks be dropped on `area`.
    func dropsTasks(on area: DropArea, of actions: TaskActionsModel) -> some View {
        modifier(TaskDropArea(area: area, actions: actions))
    }

    /// Shows the line above or below the row of `task` when dragged Tasks land there.
    /// - Parameter gap: the space between two rows; the line stands in the middle of it.
    func showsDropLine(
        at task: OrganaiserCore.Task.ID, in part: GroupPart, of actions: TaskActionsModel, gap: CGFloat = 0
    ) -> some View {
        let outside = gap == 0 ? 0 : (gap + DropLine.thickness) / 2
        // Without a gap the header above the first row, or below the last, would cover a part of the line.
        let inside = gap == 0 ? DropLine.overhang : 0
        let isFirst = part.tasks.first?.id == task
        return overlay(alignment: .top) {
            if actions.dropMark?.isLine(.above(task), in: part) == true {
                DropLine().offset(y: isFirst ? inside - outside : -outside)
            }
        }
        .overlay(alignment: .bottom) {
            if actions.dropMark?.isLine(.below(task), in: part) == true {
                DropLine().offset(y: outside - inside)
            }
        }
    }

    /// Shows the line at the start of a part without rows when dragged Tasks land there.
    func showsFirstDropLine(
        in part: GroupPart, of actions: TaskActionsModel, at edge: Alignment = .top
    ) -> some View {
        overlay(alignment: edge) {
            if actions.dropMark?.isLine(.first, in: part) == true { DropLine() }
        }
    }

    /// Says in a column of the board, or a part of it, why it does not take the dragged Tasks.
    func showsDropRefusal(in part: GroupPart, of actions: TaskActionsModel) -> some View {
        modifier(ColumnRefusal(reason: actions.dropMark?.refusal(of: part)))
    }

    /// The same at the end of the row or header of a list that the pointer is over.
    func showsDropRefusal(at area: DropArea, of actions: TaskActionsModel) -> some View {
        overlay(alignment: .trailing) {
            if let mark = actions.dropMark, mark.area == area, let reason = mark.refusal(of: area.part) {
                DropRefusal(reason).padding(.trailing, Spacing.xSmall)
            }
        }
    }
}

/// Its content is asked for only when a drag begins, not with every row.
private struct DragPicture: View {
    let row: TaskActionsModel.Row
    let content: TaskItemContent
    let actions: TaskActionsModel

    var body: some View {
        DraggedTasks(content, count: actions.dragCount(from: row)).frame(width: TrackerBoard.columnWidth)
    }
}

private struct ColumnRefusal: ViewModifier {
    let reason: String?

    func body(content: Content) -> some View {
        content
            .opacity(reason == nil ? 1 : 0.4)
            .overlay(alignment: .top) {
                if let reason { DropRefusal(reason).padding(Spacing.xSmall) }
            }
    }
}

private struct TaskDropArea: ViewModifier {
    let area: DropArea
    let actions: TaskActionsModel
    @State private var height: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .onDrop(of: [.taskDrag], delegate: TaskDropDelegate(area: area, actions: actions, height: height))
    }
}

private struct TaskDropDelegate: DropDelegate {
    let area: DropArea
    let actions: TaskActionsModel
    let height: CGFloat

    func dropEntered(info: DropInfo) { _ = dropUpdated(info: info) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: actions.dragOver(area, inLowerHalf: isLower(info)) ? .move : .forbidden)
    }

    func dropExited(info: DropInfo) { actions.dragLeft(area) }

    func performDrop(info: DropInfo) -> Bool { actions.drop(on: area, inLowerHalf: isLower(info)) }

    private func isLower(_ info: DropInfo) -> Bool { info.location.y > height / 2 }
}
