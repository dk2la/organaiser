import SwiftUI

/// The icon of a priority, drawn from its `PriorityGlyph`. It grows with Dynamic Type.
public struct PriorityIcon: View {
    private let glyph: PriorityGlyph
    @ScaledMetric(relativeTo: .body) private var size = TrackerMetrics.current.iconSize

    public init(_ glyph: PriorityGlyph) {
        self.glyph = glyph
    }

    private var unit: CGFloat { size / 14 }

    public var body: some View {
        icon
            .frame(width: size, height: size)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(glyph.name)
    }

    @ViewBuilder private var icon: some View {
        switch glyph.shape {
        case .dashes:
            HStack(spacing: 1.5 * unit) {
                ForEach(0..<3, id: \.self) { _ in bar(height: 1.5, color: glyph.color) }
            }
        case .bars(let filled):
            HStack(alignment: .bottom, spacing: 1.5 * unit) {
                ForEach(0..<3, id: \.self) { index in
                    bar(
                        height: 5 + 3 * CGFloat(index),
                        color: index < filled ? glyph.color : .trackerPriorityUnfilled)
                }
            }
        case .exclamationMark:
            CutOutExclamationMark(unit: unit)
                .fill(glyph.color.color, style: FillStyle(eoFill: true))
        }
    }

    private func bar(height: CGFloat, color: ColorRole) -> some View {
        RoundedRectangle(cornerRadius: 0.75 * unit)
            .fill(color.color)
            .frame(width: 3 * unit, height: height * unit)
    }
}

/// A round square with an exclamation mark as a hole. One path, not a blend mode: that shows what is behind the
/// icon in some places and black in others.
private struct CutOutExclamationMark: Shape {
    let unit: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path(roundedRect: rect.insetBy(dx: unit, dy: unit), cornerRadius: 3 * unit)
        let width = 1.8 * unit
        let left = rect.midX - width / 2
        path.addRoundedRect(
            in: CGRect(x: left, y: rect.midY - 4 * unit, width: width, height: 5 * unit),
            cornerSize: CGSize(width: width / 2, height: width / 2))
        path.addEllipse(in: CGRect(x: left, y: rect.midY + 2.2 * unit, width: width, height: width))
        return path
    }
}
