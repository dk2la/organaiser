import CoreGraphics

/// How Notes are set per platform (redesign prototype `.n p`, `.b.title`, `#ed`, `.in`): the second line of a row in
/// the list, and the first line and the rest of an open Note. Plain data.
public struct NoteStyle: Hashable, Sendable {
    public var snippetFont: FontSpec
    /// The first line, which is the title.
    public var titleFont: FontSpec
    public var bodyFont: FontSpec
    /// Left and right of the text.
    public var horizontalPadding: CGFloat

    /// The Mac Note list column.
    public static let listColumnWidth: CGFloat = 290
    /// The widest a line of a Note gets.
    public static let textWidth: CGFloat = 700
    /// Between the title and the text.
    public static let titleSpacing: CGFloat = Spacing.mediumPlus
    /// The text takes at least this much, so that a click below the last line starts writing.
    public static let minimumTextHeight: CGFloat = 240

    public static func `for`(_ platform: DesignPlatform) -> NoteStyle {
        switch platform {
        case .mac:
            NoteStyle(
                snippetFont: TextRole.callout.spec,
                titleFont: FontSpec(textStyle: .largeTitle, weight: .bold),
                bodyFont: FontSpec(textStyle: .body, macSize: 15.5),
                horizontalPadding: 36
            )
        case .iPhone:
            NoteStyle(
                snippetFont: TextRole.footnote.spec,
                titleFont: FontSpec(textStyle: .title, weight: .semibold),
                bodyFont: TextRole.body.spec,
                horizontalPadding: Spacing.xLarge
            )
        }
    }
}
