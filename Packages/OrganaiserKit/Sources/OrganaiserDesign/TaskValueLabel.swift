import SwiftUI

/// One small value of a Task, such as its Deadline: an icon and a short text in the value's color.
public struct TaskValueLabel: View {
    private let value: TaskValue

    public init(_ value: TaskValue) {
        self.value = value
    }

    public var body: some View {
        HStack(spacing: Spacing.xSmall + 1) {
            Image(systemName: value.systemImage).imageScale(.medium)
            Text(value.text).monospacedDigit()
        }
        .font(TrackerMetrics.current.valueFont.font)
        .foregroundStyle(value.color.color)
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(value.spoken)
    }
}
