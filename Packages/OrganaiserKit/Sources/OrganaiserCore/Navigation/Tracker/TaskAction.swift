/// Something the user can do with a Task from its row or card. The right-click menu of the Mac and the long press
/// of the iPhone show the same list, `TrackerModel.actions(for:in:)`.
public enum TaskAction: Hashable, Sendable {
    /// A way to change the place in the Manual order without dragging.
    public enum Step: Hashable, Sendable, CaseIterable {
        case up, down, top, bottom // swiftlint:disable:this identifier_name
    }

    case open
    /// Opens the menu of values, `TrackerModel.propertyMenu(_:of:)`.
    case set(EditableProperty)
    case reorder(Step)
    case copyKey
    case moveToTrash

    /// The keyboard's action for the same, which has the shortcuts; nil when there is none.
    public var appAction: AppAction? {
        switch self {
        case .open: .openTask
        case .set(let property): property.action
        case .reorder(.up): .moveUp
        case .reorder(.down): .moveDown
        case .reorder(.top): .moveToTop
        case .reorder(.bottom): .moveToBottom
        case .copyKey: nil
        case .moveToTrash: .moveToTrash
        }
    }

    public var title: String { appAction?.title ?? "Copy Task Key" }

    /// An SF Symbol.
    public var systemImage: String {
        switch self {
        case .open: "arrow.up.forward"
        case .set(.status): "circle.dashed"
        case .set(.priority): "cellularbars"
        case .set(.project): "folder"
        case .set(.plannedDate): "sun.max"
        case .set(.deadline): "calendar"
        case .reorder(.up): "arrow.up"
        case .reorder(.down): "arrow.down"
        case .reorder(.top): "arrow.up.to.line"
        case .reorder(.bottom): "arrow.down.to.line"
        case .copyKey: "doc.on.doc"
        case .moveToTrash: "trash"
        }
    }
}
