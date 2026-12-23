import CoreGraphics

/// The measures of the Task page. Plain data.
public enum TaskPageMetrics {
    /// The widest a line of the title and the description gets.
    public static let textWidth: CGFloat = 720
    public static let sidebarWidth: CGFloat = 232
    /// Left and right of the text.
    public static let textInset: CGFloat = 40
    public static let narrowTextInset: CGFloat = Spacing.xxLarge
    /// Between the parts of the page: title and description, Checklist items, and later subtasks and timeline.
    public static let sectionSpacing: CGFloat = 28
    /// The widest the page gets as a card over the list, which stays in sight beside it.
    public static let peekWidth: CGFloat = 560
    public static let peekShadow: CGFloat = 12
    /// The fixed bar on top.
    public static let headerHeight: CGFloat = 44

    public static let titleFont = FontSpec(textStyle: .title, weight: .semibold)

    /// Whether the properties fit beside the text; otherwise they go below the title.
    public static func showsSidebar(width: CGFloat) -> Bool {
        width >= 720
    }
}
