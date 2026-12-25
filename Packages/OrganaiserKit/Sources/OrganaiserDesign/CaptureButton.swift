import SwiftUI

/// The place of the button at the bottom of the iPhone, which writes and dictates (see `EntryButtonFace`).
public enum CaptureButtonStyle {
    /// The floating button's distance from the trailing edge and from the tab bar (prototype `.pcap`).
    public static let floatingEdgeInset = Spacing.xLarge
    /// The iPhone tab bar's height, which the floating button sits above.
    public static let tabBarHeight: CGFloat = 49
    /// The floating button's bottom padding over the tab view: above the tab bar by the edge inset.
    public static let floatingBottomPadding = tabBarHeight + floatingEdgeInset
    /// The room a scrolling tab leaves at the end of its content, so the floating button covers none of
    /// it: the button's inset and height above the tab bar, plus air.
    public static let floatingContentClearance = floatingEdgeInset + EntryButtonFace.diameter + Spacing.xxLarge
}
