import CoreGraphics

/// How Notes are set per platform (prototype `.nli .s`, `.ned`): the Note list snippet (12 pt Mac,
/// 13 pt iPhone), the 22 pt bold Note title and the paper margin. Plain data.
public struct NoteStyle: Hashable, Sendable {
    public var snippetFont: FontSpec
    public var titleFont: FontSpec
    /// The Note's paper margin: 26 pt in the prototype on the Mac, 16 pt on the iPhone.
    public var horizontalPadding: CGFloat

    /// The Mac Note list column (prototype `.nlist`).
    public static let listColumnWidth: CGFloat = 290

    public static func `for`(_ platform: DesignPlatform) -> NoteStyle {
        switch platform {
        case .mac:
            NoteStyle(
                snippetFont: TextRole.callout.spec,
                titleFont: FontSpec(textStyle: .title, weight: .bold),
                horizontalPadding: Spacing.xxLarge
            )
        case .iPhone:
            NoteStyle(
                snippetFont: TextRole.footnote.spec,
                titleFont: FontSpec(textStyle: .title2, weight: .bold),
                horizontalPadding: Spacing.xLarge
            )
        }
    }
}
