import CoreGraphics
import OrganaiserCore

/// How a Status column on the board looks (prototype `.colb`): the column color, the drop-target color
/// while a Task is dragged over it, its name with the Task count in secondary text, and on closed columns
/// a note that they show only recently completed or canceled Tasks. Plain data, testable without rendering.
public enum BoardColumnStyle {
    /// The column's fill: the drop-target color under a dragged Task, the column color otherwise.
    public static func background(isDropTarget: Bool) -> ColorRole {
        isDropTarget ? .dropTarget : .column
    }

    public static let nameColor: ColorRole = .text
    public static let countColor: ColorRole = .textSecondary
    /// The header text: the prototype's 12 pt semibold name.
    public static let headerFont = FontSpec(textStyle: .subheadline, weight: .semibold)

    /// "last 7 days" on Completed and Canceled columns, which show only Tasks closed that recently; nil elsewhere.
    public static func subtitle(for category: StatusCategory) -> String? {
        category.isClosed ? "last \(Board.recentlyClosedDays) days" : nil
    }

    /// Column width on the Mac board.
    public static let width: CGFloat = 205
    /// Inside padding and the gap between cards.
    public static let padding: CGFloat = Spacing.medium
    public static let cardSpacing: CGFloat = Spacing.small
    /// Padding around the board and the gap between columns.
    /// The shortest a Status column gets, so an empty one is still a drop target.
    public static let minHeight: CGFloat = 200
    /// A dot of the iPhone Tracker's Status pager (prototype `.pager i`).
    public static let pagerDotDiameter: CGFloat = 7
    public static let boardPadding: CGFloat = Spacing.largePlus
    public static let columnSpacing: CGFloat = Spacing.large
}
