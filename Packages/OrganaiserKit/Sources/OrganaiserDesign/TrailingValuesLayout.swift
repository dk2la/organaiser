import SwiftUI

/// The values at the end of a row, on one line. Where there is no room for all, the first ones are left out: a
/// value cut in half says nothing, and the title needs its room.
struct TrailingValuesLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let shown = Self.shown(widths(of: subviews), in: proposal.width ?? .infinity, spacing: spacing)
        let sizes = subviews[shown.range].map { $0.sizeThatFits(.unspecified) }
        return CGSize(width: shown.width, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let shown = Self.shown(widths(of: subviews), in: bounds.width + 0.5, spacing: spacing).range
        var left = bounds.minX
        for index in subviews.indices {
            guard shown.contains(index) else {
                // A layout cannot take a view away: this one goes where the list cuts it off.
                subviews[index].place(at: CGPoint(x: bounds.maxX + 10_000, y: bounds.midY), proposal: .unspecified)
                continue
            }
            subviews[index].place(at: CGPoint(x: left, y: bounds.midY), anchor: .leading, proposal: .unspecified)
            left += subviews[index].sizeThatFits(.unspecified).width + spacing
        }
    }

    private func widths(of subviews: Subviews) -> [CGFloat] {
        subviews.map { $0.sizeThatFits(.unspecified).width }
    }

    /// The last ones that fit into `room`, and the width they take together.
    static func shown(_ widths: [CGFloat], in room: CGFloat, spacing: CGFloat) -> (range: Range<Int>, width: CGFloat) {
        var (first, total) = (widths.count, CGFloat(0))
        for index in widths.indices.reversed() {
            let wider = total + widths[index] + (first == widths.count ? 0 : spacing)
            if wider > room { break }
            (first, total) = (index, wider)
        }
        return (first..<widths.count, total)
    }
}
