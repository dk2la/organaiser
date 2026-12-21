import CoreGraphics

/// The spacing scale (ADR 0004), in points: padding and stack spacing come from here.
public enum Spacing {
    public static let tiny: CGFloat = 2
    public static let xSmall: CGFloat = 4
    public static let small: CGFloat = 6
    public static let medium: CGFloat = 8
    public static let large: CGFloat = 12
    public static let xLarge: CGFloat = 16
    public static let xxLarge: CGFloat = 24

    /// Every spacing, smallest first.
    public static let scale: [CGFloat] = [tiny, xSmall, small, medium, large, xLarge, xxLarge]
}

/// Corner radii, in points, from the prototype.
public enum Radius {
    /// Event blocks in the Calendar.
    public static let small: CGFloat = 5
    /// Buttons, fields, segmented controls.
    public static let control: CGFloat = 7
    /// Task cards.
    public static let card: CGFloat = 8
    /// Status columns, Proposal cards.
    public static let large: CGFloat = 10
    /// Sheets and the Capture sheet.
    public static let sheet: CGFloat = 14
}
