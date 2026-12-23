import SwiftUI

/// The states a row, card or sidebar row can be in. They combine: the highlighted Task can also be selected.
public struct TrackerItemState: OptionSet, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// Under the pointer.
    public static let hovered = TrackerItemState(rawValue: 1 << 0)
    /// The one the keyboard acts on.
    public static let highlighted = TrackerItemState(rawValue: 1 << 1)
    /// Chosen for a bulk action; in the sidebar, the open view.
    public static let selected = TrackerItemState(rawValue: 1 << 2)
}

/// How a row or card shows its state. Highlighted has a ring and selected a checkmark, so neither depends
/// on color. Plain data, testable without rendering.
public struct TrackerItemStyle: Hashable, Sendable {
    /// Drawn over the surface; nil draws nothing.
    public var fill: ColorRole?
    /// Fills with the system accent at `accentFillOpacity` instead.
    public var usesAccentFill: Bool
    /// A thin line in the system accent around the item.
    public var showsRing: Bool
    public var showsCheckmark: Bool

    public static let accentFillOpacity = 0.12
    static let ringWidth: CGFloat = 1.5

    public init(_ state: TrackerItemState) {
        usesAccentFill = state.contains(.selected)
        showsRing = state.contains(.highlighted)
        showsCheckmark = state.contains(.selected)
        fill = if usesAccentFill {
            nil
        } else if state.contains(.highlighted) {
            .trackerHighlight
        } else if state.contains(.hovered) {
            .trackerHover
        } else {
            nil
        }
    }

    var fillStyle: AnyShapeStyle {
        if usesAccentFill { return AnyShapeStyle(.tint.opacity(Self.accentFillOpacity)) }
        return fill.map { AnyShapeStyle($0.color) } ?? AnyShapeStyle(.clear)
    }
}

/// The mark of a selected row or card.
struct SelectionCheckmark: View {
    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(TrackerMetrics.current.titleFont.font)
            .foregroundStyle(.tint)
    }
}
