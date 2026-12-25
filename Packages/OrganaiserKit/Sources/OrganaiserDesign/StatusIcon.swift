import SwiftUI

/// The icon of a Status, drawn from its `StatusMark`. It grows with Dynamic Type.
public struct StatusIcon: View {
    private let mark: StatusMark
    @ScaledMetric(relativeTo: .body) private var size = TrackerMetrics.current.iconSize

    public init(_ mark: StatusMark) {
        self.mark = mark
    }

    /// Everything inside is drawn in proportion to the 14 pt icon.
    private var unit: CGFloat { size / 14 }
    private var lineWidth: CGFloat { 1.5 * unit }

    public var body: some View {
        icon
            .foregroundStyle(mark.color.color)
            .padding(0.5 * unit)
            .frame(width: size, height: size)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(mark.name)
    }

    @ViewBuilder private var icon: some View {
        switch mark.shape {
        case .dashedCircle:
            // Twelve dashes around the middle of the line, so they meet evenly at the top.
            let step = .pi * (13 * unit - lineWidth) / 12
            Circle().strokeBorder(style: StrokeStyle(lineWidth: lineWidth, dash: [step * 0.55, step * 0.45]))
        case .circle:
            Circle().strokeBorder(lineWidth: lineWidth)
        case .pie(let share):
            Circle().strokeBorder(lineWidth: lineWidth)
                .overlay { PieShape(share: share).padding(3 * unit) }
        case .checkmark:
            disc(CheckmarkShape())
        case .cross:
            disc(CrossShape())
        }
    }

    /// A full circle with `glyph` cut out, so that it works on any background.
    private func disc(_ glyph: some Shape) -> some View {
        ZStack {
            Circle()
            glyph
                .stroke(style: StrokeStyle(lineWidth: 1.6 * unit, lineCap: .round, lineJoin: .round))
                .blendMode(.destinationOut)
        }
        .compositingGroup()
    }
}

/// A slice of a circle, clockwise from the top.
private struct PieShape: Shape {
    var share: Double

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        return Path { path in
            path.move(to: center)
            path.addArc(
                center: center, radius: min(rect.width, rect.height) / 2,
                startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * share), clockwise: false)
            path.closeSubpath()
        }
    }
}

private struct CheckmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: rect.point(0.29, 0.52))
            path.addLine(to: rect.point(0.44, 0.67))
            path.addLine(to: rect.point(0.71, 0.36))
        }
    }
}

private struct CrossShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: rect.point(0.34, 0.34))
            path.addLine(to: rect.point(0.66, 0.66))
            path.move(to: rect.point(0.66, 0.34))
            path.addLine(to: rect.point(0.34, 0.66))
        }
    }
}

private extension CGRect {
    /// A point at a share of the width and height.
    func point(_ horizontal: CGFloat, _ vertical: CGFloat) -> CGPoint {
        CGPoint(x: minX + width * horizontal, y: minY + height * vertical)
    }
}
