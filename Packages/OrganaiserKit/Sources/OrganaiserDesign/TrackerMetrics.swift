import SwiftUI

/// Sizes and type of the Tracker's rows, cards and headers, which differ between Mac and iPhone.
/// Plain data, testable without rendering.
public struct TrackerMetrics: Hashable, Sendable {
    /// Status and priority icons at the default text size; they grow with Dynamic Type.
    public var iconSize: CGFloat
    /// Between an icon and what follows it.
    public var iconSpacing: CGFloat
    public var titleFont: FontSpec
    /// Task keys and counts, with digits of equal width.
    public var keyFont: FontSpec
    public var valueFont: FontSpec
    public var headerFont: FontSpec
    public var rowMinHeight: CGFloat
    /// The smallest target for a click or a tap.
    public var minimumTarget: CGFloat
    public var horizontalPadding: CGFloat
    /// How much lower a chip looks than its target, above and below.
    public var chipInset: CGFloat

    public static func `for`(_ platform: DesignPlatform) -> TrackerMetrics {
        switch platform {
        case .mac:
            TrackerMetrics(
                iconSize: 14,
                iconSpacing: Spacing.medium,
                titleFont: FontSpec(textStyle: .body),
                keyFont: FontSpec(textStyle: .callout),
                valueFont: FontSpec(textStyle: .callout),
                headerFont: FontSpec(textStyle: .body, weight: .semibold),
                rowMinHeight: 34,
                minimumTarget: 24,
                horizontalPadding: Spacing.medium,
                chipInset: 0)
        case .iPhone:
            TrackerMetrics(
                iconSize: 17,
                iconSpacing: Spacing.mediumPlus,
                titleFont: FontSpec(textStyle: .callout),
                keyFont: FontSpec(textStyle: .footnote),
                valueFont: FontSpec(textStyle: .footnote),
                headerFont: FontSpec(textStyle: .subheadline, weight: .semibold),
                rowMinHeight: 44,
                minimumTarget: 44,
                horizontalPadding: Spacing.xLarge,
                chipInset: Spacing.small)
        }
    }

    public static var current: TrackerMetrics { .for(.current) }
}
