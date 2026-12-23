import SwiftUI

/// Draws a `TaskPropertyIcon` in the room every icon of the Tracker takes.
public struct TaskPropertyIconView: View {
    private let icon: TaskPropertyIcon
    private let color: ColorRole
    @ScaledMetric(relativeTo: .body) private var size = TrackerMetrics.current.iconSize

    /// - Parameter color: for symbols; Status and priority icons have their own.
    public init(_ icon: TaskPropertyIcon, color: ColorRole = .trackerTextSecondary) {
        self.icon = icon
        self.color = color
    }

    public var body: some View {
        Group {
            switch icon {
            case .status(let mark): StatusIcon(mark)
            case .priority(let glyph): PriorityIcon(glyph)
            case .symbol(let name):
                Image(systemName: name)
                    .font(TrackerMetrics.current.valueFont.font)
                    .foregroundStyle(color.color)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: size, height: size)
    }
}

/// The label of a property on the Task page: icon and value. Use it in a button with `TrackerButtonStyle`.
public struct TaskPropertyLabel: View {
    private let content: TaskPropertyContent

    public init(_ content: TaskPropertyContent) {
        self.content = content
    }

    public var body: some View {
        TrackerActionLabel(
            content.text, icon: content.icon, color: content.color,
            iconColor: content.color == .text ? .trackerTextSecondary : content.color)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(content.spoken)
    }
}

/// An icon and a text in the measures of the Tracker, e.g. for "Add" or a link to an Event.
public struct TrackerActionLabel: View {
    private let text: String
    private let icon: TaskPropertyIcon
    private let color: ColorRole
    private let iconColor: ColorRole
    private let metrics = TrackerMetrics.current

    public init(
        _ text: String, icon: TaskPropertyIcon, color: ColorRole = .text,
        iconColor: ColorRole = .trackerTextSecondary
    ) {
        self.text = text
        self.icon = icon
        self.color = color
        self.iconColor = iconColor
    }

    public var body: some View {
        HStack(spacing: metrics.iconSpacing) {
            TaskPropertyIconView(icon, color: iconColor)
            Text(text)
                .font(metrics.titleFont.font)
                .foregroundStyle(color.color)
                .lineLimit(1)
        }
    }
}

/// A button of the Tracker that shows no frame until the pointer is over it or its menu is open.
public struct TrackerButtonStyle: ButtonStyle {
    private let isOpen: Bool

    public init(isOpen: Bool = false) {
        self.isOpen = isOpen
    }

    public func makeBody(configuration: Configuration) -> some View {
        Surface(configuration: configuration, isOpen: isOpen)
    }

    private struct Surface: View {
        let configuration: Configuration
        let isOpen: Bool
        @State private var isHovered = false

        private var fill: ColorRole? {
            isOpen || configuration.isPressed ? .trackerHighlight : isHovered ? .trackerHover : nil
        }

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: Radius.control)
            configuration.label
                .padding(.horizontal, Spacing.medium)
                .frame(minHeight: max(TrackerMetrics.current.minimumTarget, 28))
                .background { if let fill { shape.fill(fill.color) } }
                .contentShape(shape)
                .onHover { isHovered = $0 }
        }
    }
}
