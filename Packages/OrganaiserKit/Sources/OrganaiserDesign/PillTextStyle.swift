/// The pill's text (prototype `.pill`, 11 pt): subheadline on the Mac, caption on the iPhone. Plain data.
public struct PillTextStyle: Hashable, Sendable {
    public var font: FontSpec

    public static func `for`(_ platform: DesignPlatform) -> PillTextStyle {
        switch platform {
        case .mac: PillTextStyle(font: TextRole.subheadline.spec)
        case .iPhone: PillTextStyle(font: TextRole.caption.spec)
        }
    }
}
