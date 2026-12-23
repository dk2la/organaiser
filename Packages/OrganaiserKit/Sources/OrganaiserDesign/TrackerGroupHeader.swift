import SwiftUI

/// What the header of a group of Tasks shows. Plain data.
public struct TrackerGroupHeaderContent: Hashable, Sendable {
    public enum Icon: Hashable, Sendable {
        case status(StatusMark)
        case priority(PriorityGlyph)
        case symbol(String)
    }

    public var name: String
    /// nil for a group that has no icon, such as "Overdue" in Today.
    public var icon: Icon?
    public var count: Int

    public init(name: String, icon: Icon? = nil, count: Int) {
        self.name = name
        self.icon = icon
        self.count = count
    }

    /// The group of a Status or, across Projects, of a category.
    public init(status: StatusMark, count: Int) {
        self.init(name: status.name, icon: .status(status), count: count)
    }

    /// What VoiceOver reads: "To Do, 4 Tasks".
    public var sentence: String { "\(name), \(TaskCount.text(count))" }
}

/// A number of Tasks in words, for VoiceOver.
enum TaskCount {
    static func text(_ count: Int) -> String {
        switch count {
        case 0: "no Tasks"
        case 1: "1 Task"
        default: "\(count) Tasks"
        }
    }
}

/// The header of a group of Tasks: icon, name, count and, when it can take new Tasks, a `+` button.
public struct TrackerGroupHeader: View {
    /// Where the header stands.
    public enum Placement: Sendable {
        /// Over the rows of a list, on a quiet strip.
        case list
        /// Over a column of the board, without a background.
        case column
    }

    private let content: TrackerGroupHeaderContent
    private let placement: Placement
    private let onAdd: (() -> Void)?
    private let metrics = TrackerMetrics.current

    /// - Parameter onAdd: creates a Task in this group; nil shows no `+`.
    public init(
        _ content: TrackerGroupHeaderContent, placement: Placement = .list, onAdd: (() -> Void)? = nil
    ) {
        self.content = content
        self.placement = placement
        self.onAdd = onAdd
    }

    public var body: some View {
        HStack(spacing: Spacing.medium) {
            HStack(spacing: metrics.iconSpacing) {
                icon
                Text(content.name)
                    .font(metrics.headerFont.font)
                    .foregroundStyle(ColorRole.text.color)
                    .lineLimit(1)
                Text(content.count, format: .number)
                    .font(metrics.keyFont.font)
                    .monospacedDigit()
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
                    .fixedSize()
            }
            .padding(.vertical, Spacing.xSmall)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(content.sentence)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if let onAdd {
                Button("New Task in \(content.name)", systemImage: "plus", action: onAdd)
                    .buttonStyle(TrackerAddButtonStyle())
            }
        }
        // The icon stands over the priorities or Status icons of the rows, or the text of the cards.
        .padding(.leading, placement == .list ? metrics.horizontalPadding : TaskBoardCard.horizontalPadding)
        .padding(.trailing, onAdd == nil ? metrics.horizontalPadding : Spacing.xSmall)
        .frame(minHeight: max(metrics.minimumTarget, 32))
        .background {
            if placement == .list {
                #if os(macOS)
                RoundedRectangle(cornerRadius: Radius.control).fill(ColorRole.trackerGroupHeader.color)
                #else
                ColorRole.trackerGroupHeader.color
                #endif
            }
        }
    }

    @ViewBuilder private var icon: some View {
        switch content.icon {
        case .status(let mark): StatusIcon(mark)
        case .priority(let glyph): PriorityIcon(glyph)
        case .symbol(let name):
            Image(systemName: name)
                .font(metrics.keyFont.font)
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
        case nil: EmptyView()
        }
    }
}

/// The `+` of a group: an icon that lights up under the pointer and gives way a little when pressed.
private struct TrackerAddButtonStyle: ButtonStyle {
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let side = TrackerMetrics.current.minimumTarget
        configuration.label
            .labelStyle(.iconOnly)
            .font(TrackerMetrics.current.titleFont.font)
            .foregroundStyle((isHovered ? ColorRole.text : .trackerTextSecondary).color)
            .frame(minWidth: side, minHeight: side)
            .background {
                if isHovered {
                    RoundedRectangle(cornerRadius: Radius.small).fill(ColorRole.trackerHighlight.color)
                }
            }
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .onHover { isHovered = $0 }
    }
}
