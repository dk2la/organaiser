import CoreGraphics

/// How Notes are set per platform (redesign prototype `.n p` and `.in`): the second line of a row in the list, and the
/// space around an open Note, whose text `EditorMeasures` sets. Plain data.
public struct NoteStyle: Hashable, Sendable {
    public var snippetFont: FontSpec
    /// Left and right of the text.
    public var horizontalPadding: CGFloat

    /// The Mac Note list column.
    public static let listColumnWidth: CGFloat = 290
    /// The widest a line of a Note gets.
    public static let textWidth: CGFloat = 700

    public static func `for`(_ platform: DesignPlatform) -> NoteStyle {
        switch platform {
        case .mac:
            NoteStyle(snippetFont: TextRole.callout.spec, horizontalPadding: 36)
        case .iPhone:
            NoteStyle(snippetFont: TextRole.footnote.spec, horizontalPadding: Spacing.xLarge)
        }
    }
}
