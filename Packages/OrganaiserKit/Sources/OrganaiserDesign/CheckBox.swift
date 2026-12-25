import SwiftUI

/// The square of a Checklist item or a line of a to-do list (`.b.todo::before`): an outline, and the accent with a
/// tick when it is done.
public struct CheckBox: View {
    private let isDone: Bool
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 15

    public init(isDone: Bool) { self.isDone = isDone }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 4 / 15)
        ZStack {
            if isDone {
                shape.fill(ColorRole.accent.color)
                Tick().stroke(ColorRole.background.color, style: StrokeStyle(lineWidth: size * 2 / 15))
            } else {
                shape.strokeBorder(ColorRole.textTertiary.color, lineWidth: size / 10)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private struct Tick: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.minX + rect.width * 0.25, y: rect.minY + rect.height * 0.52))
                path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.43, y: rect.minY + rect.height * 0.7))
                path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.76, y: rect.minY + rect.height * 0.3))
            }
        }
    }
}
