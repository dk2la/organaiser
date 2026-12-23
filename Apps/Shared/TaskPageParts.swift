import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The heading of a part of the Task page, with a number that belongs to it, e.g. "2/5".
struct TaskPageSectionTitle: View {
    private let title: String
    private let detail: String?

    init(_ title: String, detail: String? = nil) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        HStack(spacing: Spacing.medium) {
            Text(title)
                .font(TrackerMetrics.current.headerFont.font)
                .foregroundStyle(ColorRole.text.color)
                .accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail)
                    .font(TrackerMetrics.current.keyFont.font)
                    .monospacedDigit()
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
            }
        }
        .padding(.bottom, Spacing.small)
    }
}

/// A line of a list on the Task page: something to tick, the content and, behind a button and the right click, what
/// else can be done with it.
struct TaskPageItemRow<Mark: View, Content: View, Actions: View>: View {
    @ViewBuilder let mark: Mark
    @ViewBuilder let content: Content
    @ViewBuilder let actions: Actions
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: Self.alignment, spacing: TrackerMetrics.current.iconSpacing) {
            mark
            content
            TaskPageMoreMenu(isShown: isHovered) { actions }
        }
        .font(TrackerMetrics.current.titleFont.font)
        .padding(.vertical, Self.padding)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .contextMenu { actions }
    }

    #if os(macOS)
    private static var alignment: VerticalAlignment { .firstTextBaseline }
    private static var padding: CGFloat { Spacing.small }
    #else
    // The parts are as high as a finger needs.
    private static var alignment: VerticalAlignment { .center }
    private static var padding: CGFloat { 0 }
    #endif
}

extension View {
    /// Makes room for a finger around something small on the iPhone; on the Mac it stays as it is.
    @ViewBuilder
    func touchTarget() -> some View {
        #if os(macOS)
        self
        #else
        frame(minWidth: TrackerMetrics.current.minimumTarget, minHeight: TrackerMetrics.current.minimumTarget)
            .contentShape(Rectangle())
        #endif
    }

    /// The same for something that is wide enough already.
    @ViewBuilder
    func touchHeight() -> some View {
        #if os(macOS)
        self
        #else
        frame(minHeight: TrackerMetrics.current.minimumTarget)
        #endif
    }
}

#if os(macOS)
extension View {
    /// For a button that shows only while the pointer is over its line. It keeps its room, so that nothing moves, and
    /// it also shows while it has the keyboard focus and with VoiceOver, which skips what cannot be seen.
    func showsOnHover(_ isHovered: Bool) -> some View { modifier(ShownOnHover(isHovered: isHovered)) }
}

private struct ShownOnHover: ViewModifier {
    let isHovered: Bool
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn

    func body(content: Content) -> some View {
        content
            .focused($isFocused)
            .opacity(isHovered || isFocused || isVoiceOverOn ? 1 : 0)
    }
}
#endif

/// The "…" of a line. On the Mac it shows only while the pointer is over the line.
struct TaskPageMoreMenu<Actions: View>: View {
    let isShown: Bool
    @ViewBuilder let actions: Actions

    var body: some View {
        Menu("Actions", systemImage: "ellipsis") { actions }
            .labelStyle(.iconOnly)
            .menuIndicator(.hidden)
            .touchTarget()
            .fixedSize()
            #if os(macOS)
            .menuStyle(.borderlessButton)
            .showsOnHover(isShown)
            #else
            .foregroundStyle(ColorRole.trackerTextSecondary.color)
            #endif
    }
}

/// What the page of a Task in Trash shows.
struct TaskPageInTrash: View {
    let model: TaskPageModel

    var body: some View {
        ContentUnavailableView {
            Label("This Task is in Trash", systemImage: "trash")
        } description: {
            if let message = model.errorMessage { Text(message) }
        } actions: {
            Button("Restore") { _Concurrency.Task { await model.restore() } }
        }
    }
}

/// What can be done with a Checklist item besides ticking and editing it.
struct TaskPageChecklistActions: View {
    let item: ChecklistItem.ID
    let model: TaskPageModel

    var body: some View {
        Button("Promote to Subtask", systemImage: "arrow.up.forward.square") {
            _Concurrency.Task { await model.promoteItem(item) }
        }
        Button("Move Up", systemImage: "arrow.up") {
            _Concurrency.Task { await model.moveItem(item, by: -1) }
        }
        .disabled(!model.canMoveItem(item, by: -1))
        Button("Move Down", systemImage: "arrow.down") {
            _Concurrency.Task { await model.moveItem(item, by: 1) }
        }
        .disabled(!model.canMoveItem(item, by: 1))
        Divider()
        Button("Remove", systemImage: "trash", role: .destructive) {
            _Concurrency.Task { await model.removeItem(item) }
        }
    }
}

extension TaskPageModel {
    /// What the button of a property shows; nil when it is not set.
    func content(of property: EditableProperty) -> TaskPropertyContent? {
        details.flatMap { TaskPropertyContent(property, of: $0, in: statuses, project: project, on: .current()) }
    }
}

/// When an Event of the Task starts, e.g. "Tomorrow, 15:00".
func eventTime(_ start: Date, isAllDay: Bool) -> String {
    let day = RelativeDays.current().short(Day(containing: start, in: .current))
    return isAllDay ? day : "\(day), \(start.formatted(date: .omitted, time: .shortened))"
}
