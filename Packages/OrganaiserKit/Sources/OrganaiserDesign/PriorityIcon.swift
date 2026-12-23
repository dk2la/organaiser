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
            ZStack {
                RoundedRectangle(cornerRadius: 3 * unit).padding(unit)
                VStack(spacing: 1.2 * unit) {
                    Capsule().frame(width: 1.8 * unit, height: 5 * unit)
                    Circle().frame(width: 1.8 * unit, height: 1.8 * unit)
                }
                .blendMode(.destinationOut)
            }
            .compositingGroup()
            .foregroundStyle(glyph.color.color)
        }
    }

    private func bar(height: CGFloat, color: ColorRole) -> some View {
        RoundedRectangle(cornerRadius: 0.75 * unit)
            .fill(color.color)
            .frame(width: 3 * unit, height: height * unit)
    }
}
